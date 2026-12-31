import SwiftUI
import HabitCore

struct InsightsView: View {
    @Environment(AppModel.self) private var model
    @State private var showMonth = false

    var body: some View {
        let days = DayKey.range(endingAt: model.today, count: 7)
        NavigationStack {
            List {
                let insights = model.insights
                if !insights.isEmpty {
                    Section {
                        ForEach(insights) { insight in InsightRow(insight: insight) }
                    } header: {
                        Text("What stands out")
                    } footer: {
                        Text("Worked out on your iPhone from what you logged. It describes what happened and doesn't give health or dose advice.")
                    }
                }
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
                        HStack {
                            Label("Your month and doctor summary", systemImage: "calendar")
                            Spacer()
                            if !model.isPro { Text("Pro").foregroundStyle(.secondary) }
                        }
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
            .settingsButton()
            .brandHeader("Insights", subtitle: "What stands out, your last seven days and your month.", systemImage: "chart.bar.fill")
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

private struct InsightRow: View {
    @Environment(AppModel.self) private var model
    let insight: Insight
    @State private var changed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(insight.title, systemImage: insight.icon)
                .font(.headline)
                .foregroundStyle(insight.ready ? Color.accentColor : .secondary)
            ForEach(insight.lines, id: \.self) { line in
                Text(line)
                    .font(.subheadline)
                    .foregroundStyle(insight.ready ? .primary : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let id = insight.habitID, let goal = insight.suggestedGoal, let text = insight.suggestedGoalText {
                if changed {
                    Label("Goal changed to \(text)", systemImage: "checkmark").font(.subheadline.weight(.medium))
                        .foregroundStyle(.green)
                } else {
                    Button("Change the goal to \(text)") {
                        model.setGoal(habitID: id, goal)
                        changed = true
                    }
                    .buttonStyle(.bordered)
                    .font(.subheadline)
                    .padding(.top, 2)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
