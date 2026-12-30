import SwiftUI
import WidgetKit
import AppIntents
import HabitCore

// MARK: - Bundle

@main
struct HabitWidgetsBundle: WidgetBundle {
    var body: some Widget {
        WaterWidget()
        StepsWidget()
        TodayWidget()
        DailyLineWidget()
        WaterControl()
    }
}

// MARK: - Timeline

struct GlanceEntry: TimelineEntry {
    let date: Date
    let glance: Glance
    /// False when this install can't see the app's data (no App Group).
    let canReachData: Bool

    static var sample: GlanceEntry {
        var data = Defaults.newData()
        let day = DayKey.key(for: Date())
        for _ in 0..<3 { _ = data.logGlassOfWater(day: day, source: .app) }
        if let steps = data.habit(.steps) { data.log(steps.id, value: 5_230, day: day) }
        return GlanceEntry(date: Date(), glance: Glance(data, day: day), canReachData: true)
    }
}

struct GlanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlanceEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) {
        completion(context.isPreview ? .sample : entry(at: Date()))
    }

    /// One entry now and one at midnight, so the counts go back to zero on a new day.
    /// The app reloads the widgets whenever it saves, including after reading Apple Health.
    func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) {
        let now = Date()
        let calendar = Calendar.current
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
            ?? now.addingTimeInterval(6 * 3600)
        let entries = [entry(at: now), entry(at: midnight)]
        completion(Timeline(entries: entries, policy: .after(midnight.addingTimeInterval(60))))
    }

    private func entry(at date: Date) -> GlanceEntry {
        guard HabitData.canReachData else {
            return GlanceEntry(date: date, glance: Glance(Defaults.newData(), day: DayKey.key(for: date)),
                               canReachData: false)
        }
        return GlanceEntry(date: date, glance: HabitData.glance(at: date), canReachData: true)
    }
}

// MARK: - Water

struct WaterWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WaterWidget", provider: GlanceProvider()) { entry in
            WaterWidgetView(entry: entry)
                .containerBackground(for: .widget) { PastelBackground(color: .blue) }
        }
        .configurationDisplayName("Water")
        .description("Today's water, with a button to add a glass.")
        .supportedFamilies([.systemSmall, .systemMedium,
                            .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct WaterWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: GlanceEntry

    var body: some View {
        if !entry.canReachData {
            NoticeView(icon: "drop.fill", text: "Open the app to log water. This install can't share data with widgets.")
        } else if let water = entry.glance.water {
            switch family {
            case .accessoryCircular:
                Gauge(value: water.fraction) {
                    Image(systemName: "drop.fill")
                } currentValueLabel: {
                    Text(water.amount)
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .widgetAccentable()
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    Label(water.done ? "Water, goal reached" : "Water", systemImage: water.done ? "checkmark.circle.fill" : "drop.fill")
                        .font(.headline).widgetAccentable()
                    Text(water.text).font(.caption)
                    ProgressView(value: water.fraction)
                }
            case .accessoryInline:
                Label(water.text, systemImage: "drop.fill")
            case .systemMedium:
                HStack(spacing: 16) {
                    Ring(fraction: water.fraction, color: .blue, icon: "drop.fill")
                        .frame(width: 84, height: 84)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Water").font(.headline)
                        Text(water.text).font(.subheadline).foregroundStyle(.secondary)
                        if water.done {
                            Text("Goal reached").font(.caption.bold()).foregroundStyle(.blue)
                        }
                        Spacer(minLength: 0)
                        AddGlassButton()
                    }
                    Spacer(minLength: 0)
                }
            default:
                VStack(alignment: .leading, spacing: 2) {
                    Label("Water", systemImage: "drop.fill")
                        .font(.caption.bold())
                        .foregroundStyle(.blue)
                    Spacer(minLength: 0)
                    Text(water.amount)
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .contentTransition(.numericText())
                    Text("of \(water.goalAmount) \(water.unit)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    AddGlassButton()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            NoticeView(icon: "drop.fill", text: "Water is turned off. Turn it on in the app's Settings.")
        }
    }
}

struct AddGlassButton: View {
    var body: some View {
        Button(intent: LogWaterFromWidgetIntent()) {
            Label("Glass", systemImage: "plus")
                .font(.caption.bold())
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(.blue)
    }
}

// MARK: - Steps

struct StepsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StepsWidget", provider: GlanceProvider()) { entry in
            StepsWidgetView(entry: entry)
                .containerBackground(for: .widget) { PastelBackground(color: .green) }
        }
        .configurationDisplayName("Steps")
        .description("Today's steps against your goal, as last read from Apple Health.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct StepsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: GlanceEntry

    var body: some View {
        if !entry.canReachData {
            NoticeView(icon: "figure.walk", text: "Open the app to see steps. This install can't share data with widgets.")
        } else if let steps = entry.glance.steps {
            switch family {
            case .accessoryCircular:
                Gauge(value: steps.fraction) {
                    Image(systemName: "figure.walk")
                } currentValueLabel: {
                    Text(Format.compactThousands(steps.value))
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .widgetAccentable()
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    Label(steps.done ? "Steps, goal reached" : "Steps", systemImage: steps.done ? "checkmark.circle.fill" : "figure.walk")
                        .font(.headline).widgetAccentable()
                    Text(steps.text).font(.caption)
                    ProgressView(value: steps.fraction)
                }
            case .accessoryInline:
                Label(steps.text, systemImage: "figure.walk")
            default:
                VStack(spacing: 6) {
                    ZStack {
                        Ring(fraction: steps.fraction, color: .green, icon: nil)
                        VStack(spacing: 0) {
                            Text(steps.amount)
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .minimumScaleFactor(0.6)
                                .lineLimit(1)
                            Text("of \(steps.goalAmount)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 14)
                    }
                    if let updated = entry.glance.stepsUpdated {
                        Text("Updated \(updated, style: .time)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        Label("Steps", systemImage: "figure.walk")
                            .font(.caption2.bold())
                            .foregroundStyle(.green)
                    }
                }
            }
        } else {
            NoticeView(icon: "figure.walk", text: "Steps are turned off. Turn them on in the app's Settings.")
        }
    }
}

// MARK: - Control Center

struct WaterControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "app.tinystride.water-control") {
            ControlWidgetButton(action: LogWaterFromControlIntent()) {
                Label("Log Water", systemImage: "drop.fill")
            }
        }
        .displayName("Log a Glass of Water")
    }
}

// MARK: - Pieces

/// A soft wash of a habit's colour over the normal widget background (Bright look).
struct PastelBackground: View {
    let color: Color
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            Color(.systemBackground)
            Brand.wash(color, dark: scheme == .dark)
        }
    }
}

struct Ring: View {
    let fraction: Double
    let color: Color
    let icon: String?

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.2), lineWidth: 9)
            Circle()
                .trim(from: 0, to: max(0.001, min(fraction, 1)))
                .stroke(color, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if let icon {
                Image(systemName: icon).font(.title2).foregroundStyle(color)
            }
        }
        .padding(5)
    }
}

struct NoticeView: View {
    @Environment(\.widgetFamily) private var family
    let icon: String
    let text: String

    var body: some View {
        switch family {
        case .accessoryCircular, .accessoryInline:
            Image(systemName: icon)
        default:
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: icon).foregroundStyle(.secondary)
                Text(text).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Today

/// Habits done today and the next dose. Medicine names show only when the
/// person turns them on for widgets; cycle details never show here.
struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlanceEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) {
        completion(context.isPreview ? .sample : entry(at: Date()))
    }

    /// An entry now, at each dose time left today (so a dose turns overdue on time), and at midnight.
    func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) {
        let now = Date()
        let calendar = Calendar.current
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
            ?? now.addingTimeInterval(6 * 3600)
        var dates = [now]
        if HabitData.canReachData {
            let data = HabitData.store.load()
            let today = DayKey.key(for: now)
            for dose in data.medicines.doses(on: today, now: now) {
                guard let at = calendar.date(bySettingHour: dose.slot.hour, minute: dose.slot.minute, second: 1, of: now),
                      at > now else { continue }
                dates.append(at)
            }
        }
        dates.append(midnight)
        let entries = Array(Set(dates)).sorted().map { entry(at: $0) }
        completion(Timeline(entries: entries, policy: .after(midnight.addingTimeInterval(60))))
    }

    private func entry(at date: Date) -> GlanceEntry {
        guard HabitData.canReachData else {
            return GlanceEntry(date: date, glance: Glance(Defaults.newData(), day: DayKey.key(for: date)),
                               canReachData: false)
        }
        return GlanceEntry(date: date, glance: HabitData.glance(at: date), canReachData: true)
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TodayWidget", provider: TodayProvider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(for: .widget) { Brand.gradient }
        }
        .configurationDisplayName("Today")
        .description("How many habits you've done today, and your next dose if you track medicines.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: GlanceEntry
    private var g: Glance { entry.glance }
    private var fraction: Double { g.habitsPlanned > 0 ? Double(g.habitsDone) / Double(g.habitsPlanned) : 0 }

    var body: some View {
        if !entry.canReachData {
            NoticeView(icon: "checkmark.circle", text: "Open Tinystride to see today. This install can't share data with widgets.")
        } else {
            switch family {
            case .accessoryCircular:
                Gauge(value: fraction) {
                    Image(systemName: "checkmark")
                } currentValueLabel: {
                    Text("\(g.habitsDone)/\(g.habitsPlanned)")
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .widgetAccentable()
            case .accessoryInline:
                if let dose = g.nextDose {
                    Label("\(dose.name) \(dose.time)", systemImage: "pills")
                } else {
                    Label(g.habitsText, systemImage: "checkmark.circle")
                }
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    Label(g.habitsText, systemImage: "checkmark.circle").font(.headline).widgetAccentable()
                    if let dose = g.nextDose {
                        Text(dose.overdue ? "\(dose.name) at \(dose.time) isn't marked" : "\(dose.name) at \(dose.time)")
                            .font(.caption)
                    } else {
                        ProgressView(value: fraction)
                    }
                }
            case .systemMedium:
                HStack(spacing: 16) {
                    ZStack {
                        Ring(fraction: fraction, color: .white, icon: nil)
                        Text("\(g.habitsDone)/\(g.habitsPlanned)")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())
                    }
                    .frame(width: 84, height: 84)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Today").font(.headline)
                        Text(g.habitsText).font(.subheadline).foregroundStyle(.secondary)
                        if let dose = g.nextDose { DoseLine(dose: dose) }
                        Spacer(minLength: 0)
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.white)
            default:
                VStack(alignment: .leading, spacing: 4) {
                    Text("Today").font(.caption.bold()).foregroundStyle(.secondary)
                    Text("\(g.habitsDone) of \(g.habitsPlanned)")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .contentTransition(.numericText())
                    Text("habits done").font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    if let dose = g.nextDose { DoseLine(dose: dose) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(.white)
            }
        }
    }
}

struct DoseLine: View {
    let dose: Glance.NextDose
    var body: some View {
        Label("\(dose.name) \(dose.time)", systemImage: "pills.fill")
            .font(.caption.bold())
            .foregroundStyle(dose.overdue ? AnyShapeStyle(Color.yellow) : AnyShapeStyle(.secondary))
            .lineLimit(1)
    }
}

// MARK: - Daily line

struct DailyLineEntry: TimelineEntry {
    let date: Date
    /// Nil when turned off or the list is empty.
    let line: String?
    let turnedOff: Bool
}

/// One entry for each of the next 7 midnights, so the line changes each day
/// without the app being opened.
struct DailyLineProvider: TimelineProvider {
    func placeholder(in context: Context) -> DailyLineEntry {
        DailyLineEntry(date: Date(), line: DailyLines.lines.first, turnedOff: false)
    }

    func getSnapshot(in context: Context, completion: @escaping (DailyLineEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entry(at: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DailyLineEntry>) -> Void) {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date())
        var entries = [entry(at: Date())]
        for offset in 1...7 {
            if let day = calendar.date(byAdding: .day, value: offset, to: start) { entries.append(entry(at: day)) }
        }
        let refresh = calendar.date(byAdding: .day, value: 7, to: start) ?? Date().addingTimeInterval(86_400)
        completion(Timeline(entries: entries, policy: .after(refresh)))
    }

    private func entry(at date: Date) -> DailyLineEntry {
        let settings = HabitData.canReachData ? HabitData.store.load().settings : AppSettings()
        let day = DayKey.key(for: date)
        guard settings.showDailyLine else { return DailyLineEntry(date: date, line: nil, turnedOff: true) }
        let line = DailyLines.line(for: day, start: settings.dailyLineStart ?? DayKey.key(for: Date()))
        return DailyLineEntry(date: date, line: line, turnedOff: false)
    }
}

struct DailyLineWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DailyLineWidget", provider: DailyLineProvider()) { entry in
            DailyLineView(entry: entry)
                .containerBackground(for: .widget) { Brand.gradient }
        }
        .configurationDisplayName("Daily line")
        .description("A short line that changes each day, the same one as on Today.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

struct DailyLineView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DailyLineEntry

    private var text: String {
        if let line = entry.line { return line }
        return entry.turnedOff ? "The daily line is off in Tinystride's Settings." : "Open Tinystride for today's line."
    }

    var body: some View {
        switch family {
        case .accessoryInline:
            Text(text)
        case .accessoryRectangular:
            Text(text)
                .font(.headline)
                .minimumScaleFactor(0.7)
                .widgetAccentable()
        default:
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "text.quote")
                    .foregroundStyle(.secondary)
                Text(text)
                    .font(family == .systemSmall ? .headline : .title3.weight(.semibold))
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.white)
        }
    }
}
