import SwiftUI
import Charts
import HabitCore

// MARK: - Paywall

/// What Pro adds, the one-time price, and restore. Shown from Settings and
/// wherever a Pro feature is tapped without Pro.
struct PaywallView: View {
    @Environment(AppModel.self) private var model
    @State private var store = ProStore.shared

    private let features: [(icon: String, text: String)] = [
        ("chart.bar.fill", "Sunday look-back with charts of your week"),
        ("calendar", "Your month report, and a summary PDF for your doctor"),
        ("bed.double.fill", "Sleep from Apple Health"),
        ("plus.circle.fill", "As many habits of your own as you like"),
        ("square.and.arrow.up", "Export everything as a CSV file"),
        ("applewatch", "Apple Watch app: water, habit ticks and doses"),
    ]

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.isPro ? "Pro is unlocked" : "\(model.displayName) Pro")
                        .font(.title2.bold())
                    Text(model.isPro ? "Thank you. Everything below is yours."
                                     : "Pay once, keep it. No subscription and no ads.")
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }

            Section {
                ForEach(features, id: \.text) { feature in
                    Label(feature.text, systemImage: feature.icon)
                }
            }

            if !model.isPro {
                Section {
                    buyRow
                    Button("Restore purchase") {
                        Task { await store.restore() }
                    }
                } footer: {
                    Text("Everything stays on your iPhone. Pro is a one-time purchase linked to your Apple Account.")
                }
            }

            if store.testSwitchAvailable {
                Section {
                    Toggle("Pro for testing", isOn: Binding(get: { model.isPro }, set: { model.setPro($0) }))
                } footer: {
                    Text("This switch is only in test builds (sideloaded or TestFlight), so the Pro features can be tried before the App Store purchase is set up. It never shows in the App Store version.")
                }
            }
        }
        .navigationTitle("Pro")
        .brandBar()
        .navigationBarTitleDisplayMode(.inline)
        .task { if store.product == nil { await store.load() } }
    }

    @ViewBuilder private var buyRow: some View {
        switch store.state {
        case .loading:
            HStack { Text("Checking the App Store"); Spacer(); ProgressView() }
        case .purchasing:
            HStack { Text("Buying"); Spacer(); ProgressView() }
        case .pending:
            Text("Waiting for approval. Pro turns on by itself once it's approved.")
        case .unavailable:
            Text("The Pro purchase isn't set up in the App Store yet, so it can't be bought in this build.")
                .foregroundStyle(.secondary)
        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                Text(message).foregroundStyle(.red)
                buyButton
            }
        case .ready:
            buyButton
        }
    }

    @ViewBuilder private var buyButton: some View {
        if let product = store.product {
            Button {
                Task { await store.purchase() }
            } label: {
                Text("Unlock Pro for \(product.displayPrice)")
                    .bold()
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

// MARK: - Sunday look-back

struct LookBackView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private var review: WeekReview {
        WeekReview(model.data, endingAt: model.today)
    }

    var body: some View {
        NavigationStack {
            Group {
                if model.isPro {
                    content(review)
                } else {
                    PaywallView()
                }
            }
            .navigationTitle("Your week")
            .brandBar()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func content(_ review: WeekReview) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(review.headline)
                        .font(.headline)
                    Text(review.perfectDays == 1 ? "1 day with every habit done."
                                                 : "\(review.perfectDays) days with every habit done.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            } footer: {
                Text("The 7 days up to today.")
            }

            ForEach(review.rows) { row in
                Section {
                    WeekChart(row: row)
                        .frame(height: 120)
                    Text(row.summary)
                    Text(row.change)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Label(row.name, systemImage: row.icon)
                }
            }
        }
    }
}

private struct WeekChart: View {
    let row: WeekReview.Row

    private var tint: Color { HabitColor(rawValue: row.color)?.swiftUIColor ?? .accentColor }

    var body: some View {
        Chart(row.days, id: \.day) { day in
            BarMark(
                x: .value("Day", shortDay(day.day)),
                y: .value("Progress", min(day.fraction, 1) * 100)
            )
            .foregroundStyle(day.done ? tint : day.rest ? Color.secondary.opacity(0.25) : tint.opacity(0.35))
            .cornerRadius(4)
        }
        .chartYScale(domain: 0...100)
        .chartYAxis {
            AxisMarks(values: [0, 50, 100]) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let v = value.as(Int.self) { Text("\(v)%") }
                }
            }
        }
        .accessibilityLabel("\(row.name): \(row.summary)")
    }

    private func shortDay(_ key: String) -> String {
        DayKey.date(for: key).map { $0.formatted(.dateTime.weekday(.abbreviated)) } ?? key
    }
}

// MARK: - Export

struct ExportView: View {
    @Environment(AppModel.self) private var model
    @State private var fileURL: URL?
    @State private var error: String?
    @State private var rowCount = 0

    var body: some View {
        List {
            if !model.isPro {
                Section {
                    NavigationLink("Export comes with Pro") { PaywallView() }
                }
            } else {
                Section {
                    if let fileURL {
                        ShareLink(item: fileURL) {
                            Label("Share or save the CSV file", systemImage: "square.and.arrow.up")
                        }
                        Text("\(rowCount) rows, one per habit per day.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else if let error {
                        Text(error).foregroundStyle(.red)
                    } else {
                        ProgressView()
                    }
                } footer: {
                    Text("Columns: date, habit, kind, value, unit, goal, done, note. Water is in ml. Opens in Numbers, Excel or Google Sheets.")
                }
            }
        }
        .navigationTitle("Export data")
        .task(id: model.isPro) { if model.isPro { makeFile() } }
    }

    private func makeFile() {
        let csv = CSVExport.make(model.data)
        rowCount = max(csv.split(separator: "\n").count - 1, 0)
        let name = "\(model.displayName) export \(model.today).csv"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
            fileURL = url
        } catch {
            self.error = "Couldn't make the file: \(error.localizedDescription)"
        }
    }
}
