import SwiftUI
import UIKit
import LocalAuthentication
import HabitCore

// MARK: - Monthly report

struct MonthReportView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var month: String = String(DayKey.key(for: Date()).prefix(7))
    @State private var showDoctor = false

    private var report: MonthReport { MonthReport(model.data, month: month, today: model.today) }
    private var thisMonth: String { String(model.today.prefix(7)) }

    /// The monthly report is part of Pro (Sudip's choice, Dec 31, 2026).
    var body: some View {
        if model.isPro {
            report_
        } else {
            NavigationStack {
                PaywallView()
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            }
        }
    }

    private var report_: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Button { move(-1) } label: { Image(systemName: "chevron.left") }
                            .accessibilityLabel("Previous month")
                        Spacer()
                        Text(report.title).font(.headline)
                        Spacer()
                        Button { move(1) } label: { Image(systemName: "chevron.right") }
                            .disabled(month >= thisMonth)
                            .accessibilityLabel("Next month")
                    }
                    .buttonStyle(.borderless)
                    Text(report.headline).font(.subheadline)
                }

                Section("Habits") {
                    ForEach(report.rows) { row in
                        MonthRowView(row: row)
                    }
                }

                if !report.medicines.isEmpty {
                    Section {
                        ForEach(report.medicines) { med in
                            LabeledContent(med.name, value: med.text)
                        }
                    } header: {
                        Text("Medicines")
                    } footer: {
                        Text("\"Not marked\" means nothing was recorded for that dose.")
                    }
                }

                Section {
                    Button("Make a summary for your doctor", systemImage: "doc.richtext") { showDoctor = true }
                }
            }
            .navigationTitle("Your month")
            .brandBar()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $showDoctor) { NavigationStack { DoctorReportView() } }
        }
    }

    private func move(_ by: Int) {
        guard let d = DayKey.date(for: month + "-01"),
              let moved = Calendar.current.date(byAdding: .month, value: by, to: d) else { return }
        let key = String(DayKey.key(for: moved).prefix(7))
        if key <= thisMonth { month = key }
    }
}

struct MonthRowView: View {
    let row: MonthReport.Row
    private var tint: Color { HabitColor(rawValue: row.color)?.swiftUIColor ?? .accentColor }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 16)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(row.name, systemImage: row.icon).font(.headline)
                Spacer()
                Text(row.doneText).font(.subheadline).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: columns, spacing: 3) {
                ForEach(Array(row.cells.enumerated()), id: \.offset) { _, cell in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(fill(cell))
                        .overlay(RoundedRectangle(cornerRadius: 2)
                            .stroke(Color.secondary.opacity(cell == .open ? 0.4 : 0), lineWidth: 1))
                        .aspectRatio(1, contentMode: .fit)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(row.doneText)
            HStack {
                if row.bestRun >= 2 { Text("Best run \(row.bestRun) days") }
                if let average = row.average { Text(average) }
            }
            .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func fill(_ cell: MonthReport.Cell) -> Color {
        switch cell {
        case .done: return tint
        case .rest: return Color.secondary.opacity(0.2)
        case .open, .none, .future: return .clear
        }
    }
}

// MARK: - Doctor summary (PDF)

struct DoctorReportView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var from = Calendar.current.date(byAdding: .day, value: -29, to: Date()) ?? Date()
    @State private var through = Date()
    @State private var options = DoctorReport.Options(from: "", through: "")
    @State private var file: URL?
    @State private var problem: String?

    /// The doctor summary is part of Pro (Sudip's choice, Dec 31, 2026), wherever it's opened from.
    var body: some View {
        if model.isPro {
            form
        } else {
            PaywallView()
        }
    }

    private var form: some View {
        Form {
            Section {
                DatePicker("From", selection: $from, in: ...through, displayedComponents: .date)
                DatePicker("To", selection: $through, in: from...Date(), displayedComponents: .date)
                TextField("Your name on the page (optional)", text: $options.name)
            }
            Section {
                Toggle("Medicines", isOn: $options.medicines)
                Toggle("Water", isOn: $options.water)
                Toggle("Other habits", isOn: $options.habits)
                if model.cycle.enabled {
                    Toggle("Cycle", isOn: $options.cycle)
                }
            } header: {
                Text("What goes in")
            } footer: {
                Text("It lists what you logged. Days with nothing logged say so, and doses with no mark say \"not marked\". It draws no conclusions. The PDF is made on this phone and only leaves it when you share it.")
            }
            Section {
                Button("Make PDF", systemImage: "doc.richtext") { Task { await make() } }
                    .disabled(!(options.medicines || options.water || options.habits || options.cycle))
                if let file {
                    ShareLink(item: file) { Label("Share or save the PDF", systemImage: "square.and.arrow.up") }
                }
                if let problem { Text(problem).foregroundStyle(.orange) }
            }
        }
        .navigationTitle("Doctor summary")
        .brandBar()
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        .onChange(of: options) { _, _ in file = nil }
        .onChange(of: from) { _, _ in file = nil }
        .onChange(of: through) { _, _ in file = nil }
        .onDisappear { if let file { try? FileManager.default.removeItem(at: file) } }
    }

    private func make() async {
        problem = nil
        if options.cycle, model.cycle.requireFaceID {
            let context = LAContext()
            let ok = (try? await context.evaluatePolicy(.deviceOwnerAuthentication,
                                                        localizedReason: "Include your cycle data")) ?? false
            guard ok else { problem = "Cycle data stays out without Face ID or your passcode."; return }
        }
        var o = options
        o.from = DayKey.key(for: from)
        o.through = DayKey.key(for: through)
        let report = DoctorReport(model.data, options: o, today: model.today)
        do {
            file = try DoctorPDF.write(report)
        } catch {
            problem = "Couldn't make the PDF: \(error.localizedDescription)"
        }
    }
}

/// Draws the summary as an A4 PDF with simple tables, page by page.
enum DoctorPDF {
    static func write(_ report: DoctorReport) throws -> URL {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let margin: CGFloat = 40
        let width = page.width - margin * 2
        let renderer = UIGraphicsPDFRenderer(bounds: page)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Tinystride health log.pdf")

        let titleFont = UIFont.systemFont(ofSize: 20, weight: .semibold)
        let headFont = UIFont.systemFont(ofSize: 14, weight: .semibold)
        let body = UIFont.systemFont(ofSize: 10)
        let bold = UIFont.systemFont(ofSize: 10, weight: .semibold)
        let small = UIFont.systemFont(ofSize: 8.5)

        try renderer.writePDF(to: url) { ctx in
            var y: CGFloat = 0
            func newPage() {
                ctx.beginPage()
                y = margin
            }
            func draw(_ text: String, _ font: UIFont, x: CGFloat = margin, w: CGFloat = width,
                      color: UIColor = .black) -> CGFloat {
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
                let rect = (text as NSString).boundingRect(with: CGSize(width: w, height: .greatestFiniteMagnitude),
                                                           options: .usesLineFragmentOrigin, attributes: attrs, context: nil)
                (text as NSString).draw(with: CGRect(x: x, y: y, width: w, height: rect.height),
                                        options: .usesLineFragmentOrigin, attributes: attrs, context: nil)
                return ceil(rect.height)
            }
            func ensure(_ h: CGFloat) { if y + h > page.height - margin - 20 { newPage() } }

            newPage()
            y += draw(report.title, titleFont) + 4
            y += draw(report.subtitle, body, color: .darkGray) + 16

            for table in report.tables {
                ensure(60)
                y += draw(table.title, headFont) + 4
                if let note = table.note { y += draw(note, small, color: .darkGray) + 6 }
                let colW = width / CGFloat(max(table.columns.count, 1))
                func row(_ cells: [String], _ font: UIFont) {
                    let heights = cells.enumerated().map { i, c -> CGFloat in
                        let attrs: [NSAttributedString.Key: Any] = [.font: font]
                        return ceil((c as NSString).boundingRect(with: CGSize(width: colW - 6, height: .greatestFiniteMagnitude),
                                                                 options: .usesLineFragmentOrigin, attributes: attrs, context: nil).height)
                    }
                    let h = (heights.max() ?? 12) + 4
                    ensure(h)
                    let top = y
                    for (i, c) in cells.enumerated() {
                        y = top
                        _ = draw(c, font, x: margin + CGFloat(i) * colW, w: colW - 6)
                    }
                    y = top + h
                    UIColor(white: 0.88, alpha: 1).setFill()
                    UIRectFill(CGRect(x: margin, y: y - 1, width: width, height: 0.5))
                }
                row(table.columns, bold)
                for r in table.rows { row(r, body) }
                y += 16
            }
            ensure(30)
            y += draw(report.footer, small, color: .darkGray)
        }
        return url
    }
}
