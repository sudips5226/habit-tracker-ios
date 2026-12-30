import SwiftUI
import HabitCore

struct InsightsView: View {
    @Environment(AppModel.self) private var model
    @State private var showMonth = false

    var body: some View {
        let days = DayKey.range(endingAt: model.today, count: 7)
        NavigationStack {
            List {
                BrandHeader(title: "Insights", subtitle: "Your last seven days, and your month.", systemImage: "chart.bar.fill").asRow
                Section {
                    if model.habits.isEmpty {
                        ContentUnavailableView("No habits yet", systemImage: "chart.bar",
                                               description: Text("Add a habit on Today to see its progress."))
                    } else {
                        ForEach(model.habits) { habit in
                            NavigationLink {
                                HabitDetailView(habitID: habit.id)
                            } label: {
                                ActivityRow(habit: habit, days: days)
                            }
                        }
                    }
                } header: {
                    Text("Last 7 days")
                } footer: {
                    Text("Checks show completed days. A dash means rest, and a blank means the habit hadn’t started.")
                }
                Section("Reports") {
                    Button { showMonth = true } label: {
                        Label("Your month", systemImage: "calendar")
                    }
                    Button { model.showLookBack = true } label: {
                        HStack {
                            Label("Weekly review", systemImage: "chart.bar")
                            Spacer()
                            if !model.isPro { Text("Pro").foregroundStyle(.secondary) }
                        }
                    }
                }
            }
            .navigationTitle("Insights")
            .navigationBarTitleDisplayMode(.inline)
            .brandRootBar()
            .sheet(isPresented: $showMonth) { MonthReportView() }
        }
    }
}

private struct ActivityRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    let habit: Habit
    let days: [String]

    private var tone: Color { habit.dashboardColor(dark: scheme == .dark) }

    var body: some View {
        let states = days.map {
            model.index.activity(habit, day: $0, today: model.today, weekStartsOn: model.data.settings.weekStartsOn)
        }
        let done = states.filter { $0 == .done }.count
        VStack(alignment: .leading, spacing: 9) {
            Label(habit.name, systemImage: habit.dashboardSymbol)
                .font(.headline).foregroundStyle(tone)
            Text(done == 1 ? "1 day completed" : "\(done) days completed").font(.subheadline)
            if typeSize.isAccessibilitySize {
                ForEach(days.indices, id: \.self) { i in
                    Text(description(days[i], states[i])).font(.footnote)
                }
            } else {
                HStack(spacing: 4) {
                    ForEach(days.indices, id: \.self) { i in
                        VStack(spacing: 4) {
                            if let date = DayKey.date(for: days[i]) {
                                Text(date.formatted(.dateTime.weekday(.narrow))).font(.caption)
                            }
                            mark(states[i])
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(description(days[i], states[i]))
                    }
                }
            }
        }
        .padding(.vertical, 5)
    }

    @ViewBuilder private func mark(_ state: DayIndex.Activity) -> some View {
        switch state {
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(tone)
        case .rest: Image(systemName: "minus").foregroundStyle(.secondary)
        case .open: Image(systemName: "circle").foregroundStyle(.secondary)
        case .beforeStart: Color.clear.frame(height: 18)
        }
    }

    private func description(_ day: String, _ state: DayIndex.Activity) -> String {
        let title = DayKey.date(for: day)?.formatted(.dateTime.weekday().day().month()) ?? day
        switch state {
        case .done: return "\(title), done"
        case .rest: return "\(title), rest day"
        case .open: return "\(title), incomplete"
        case .beforeStart: return "\(title), before start"
        }
    }
}
