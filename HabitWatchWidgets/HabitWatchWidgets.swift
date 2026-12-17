import WidgetKit
import SwiftUI
import HabitCore

// Watch-face complications: today's water (and steps), as the watch app last saved them.

@main
struct HabitWatchWidgetsBundle: WidgetBundle {
    var body: some Widget {
        WaterComplication()
    }
}

struct WatchEntry: TimelineEntry {
    let date: Date
    let glance: WatchGlance?

    /// The glance is only for the day it was saved; after midnight water starts again at 0.
    var isToday: Bool { glance?.day == DayKey.key(for: date) }
    var waterAmount: String { isToday ? glance?.water?.amount ?? "0" : "0" }
    var waterGoal: String { glance?.water?.goalAmount ?? "" }
    var waterUnit: String { glance?.water?.unit ?? "glasses" }
    var waterFraction: Double { isToday ? glance?.water?.fraction ?? 0 : 0 }
    var stepsText: String? { isToday ? glance?.steps?.text : nil }
}

struct WatchProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchEntry { WatchEntry(date: Date(), glance: nil) }

    func getSnapshot(in context: Context, completion: @escaping (WatchEntry) -> Void) {
        completion(WatchEntry(date: Date(), glance: Self.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchEntry>) -> Void) {
        let glance = Self.load()
        let now = Date()
        let midnight = Calendar.current.startOfDay(for: now).addingTimeInterval(86_400 + 60)
        completion(Timeline(entries: [WatchEntry(date: now, glance: glance), WatchEntry(date: midnight, glance: glance)],
                            policy: .after(midnight)))
    }

    static func load() -> WatchGlance? {
        guard let container = AppGroup.container else { return nil }
        let url = container.appendingPathComponent("Watch/glance.json")
        return (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(WatchGlance.self, from: $0) }
    }
}

struct WaterComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.habittracker.watch.water", provider: WatchProvider()) { entry in
            ComplicationView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Water")
        .description("Glasses of water today.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

struct ComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WatchEntry

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: entry.waterFraction) {
                Image(systemName: "drop.fill")
            } currentValueLabel: {
                Text(entry.waterAmount)
            }
            .gaugeStyle(.accessoryCircular)
            .tint(.blue)
        case .accessoryCorner:
            Image(systemName: "drop.fill")
                .font(.title2)
                .foregroundStyle(.blue)
                .widgetLabel {
                    Gauge(value: entry.waterFraction) { Text("Water") } currentValueLabel: { Text(entry.waterAmount) }
                        .tint(.blue)
                }
        case .accessoryInline:
            Label("\(entry.waterAmount) of \(entry.waterGoal) \(entry.waterUnit)", systemImage: "drop.fill")
        default:
            VStack(alignment: .leading, spacing: 2) {
                Label("Water", systemImage: "drop.fill")
                    .font(.headline)
                    .foregroundStyle(.blue)
                Text("\(entry.waterAmount) of \(entry.waterGoal) \(entry.waterUnit)")
                if let steps = entry.stepsText {
                    Text(steps)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
