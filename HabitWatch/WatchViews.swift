import SwiftUI
import HabitCore

struct ContentView: View {
    @Environment(WatchModel.self) private var model
    @State private var page = WatchModel.startsOnHabits ? 1 : 0

    var body: some View {
        NavigationStack {
            if let snapshot = model.snapshot {
                if snapshot.pro {
                    TabView(selection: $page) {
                        if !model.doses.isEmpty {
                            DosesPage().tag(2)
                                .containerBackground(Brand.violet.gradient, for: .tabView)
                        }
                        WaterPage().tag(0)
                            .containerBackground(Color.blue.gradient, for: .tabView)
                        HabitsPage(snapshot: snapshot).tag(1)
                            .containerBackground(Brand.indigo.gradient, for: .tabView)
                    }
                    .tabViewStyle(.verticalPage)
                    .tint(.white)
                } else {
                    ContentUnavailableView {
                        Label("Comes with Pro", systemImage: "star.fill")
                    } description: {
                        Text("Unlock Pro in \(model.displayName) on your iPhone to use the watch app.")
                    }
                }
            } else {
                ContentUnavailableView {
                    Label("Open \(model.displayName) on your iPhone", systemImage: "iphone")
                } description: {
                    Text("The watch gets your habits from the iPhone app.")
                }
            }
        }
    }
}

/// A big + button for water, with today's count around it.
struct WaterPage: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        VStack(spacing: 6) {
            if let water = model.water {
                Button {
                    model.addGlass()
                } label: {
                    ZStack {
                        Circle()
                            .stroke(Color.white.opacity(0.3), lineWidth: 10)
                        Circle()
                            .trim(from: 0, to: water.fraction)
                            .stroke(Color.white, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        VStack(spacing: 0) {
                            Image(systemName: "plus")
                                .font(.title2.bold())
                            Text(water.amount)
                                .font(.system(.title, design: .rounded).bold())
                                .monospacedDigit()
                        }
                        .foregroundStyle(.white)
                    }
                    .padding(8)
                }
                .buttonStyle(.plain)
                .handGestureShortcut(.primaryAction)
                .accessibilityLabel("Add a glass of water. \(water.text) today.")

                Text(water.done ? "Goal reached" : water.text)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if model.waitingForPhone > 0 {
                    Text("Sending to iPhone")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else {
                ContentUnavailableView("Water is off", systemImage: "drop",
                                       description: Text("Turn it on in Settings on your iPhone."))
            }
        }
        .navigationTitle("Water")
    }
}

/// Today's habits as the iPhone sees them, with water and steps from the watch.
struct HabitsPage: View {
    @Environment(WatchModel.self) private var model
    let snapshot: WatchSnapshot

    var body: some View {
        List {
            ForEach(snapshot.items) { item in
                if item.canTick == true {
                    Button { model.toggle(item) } label: { row(item) }
                        .accessibilityHint(done(item) ? "Double-tap to untick" : "Double-tap to tick")
                } else {
                    row(item)
                }
            }
            if model.actionsWaiting > 0, !model.phoneReachable {
                Text("Saved on the watch. Your iPhone gets it when it's nearby.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Today")
    }

    private func row(_ item: WatchSnapshot.Item) -> some View {
        HStack(spacing: 10) {
            Image(systemName: done(item) ? "checkmark.circle.fill" : (item.canTick == true ? "circle" : item.icon))
                .foregroundStyle(tint(item))
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.headline)
                Text(done(item) && item.canTick == true ? "Done" : detail(item))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func detail(_ item: WatchSnapshot.Item) -> String {
        guard snapshot.day == model.today else {
            return item.kind == .water ? model.water?.text ?? "" : item.kind == .steps ? model.steps?.text ?? "" : "Open the iPhone app"
        }
        switch item.kind {
        case .water: return model.water?.text ?? item.detail
        case .steps: return model.steps?.text ?? item.detail
        default: return item.detail
        }
    }

    private func done(_ item: WatchSnapshot.Item) -> Bool {
        switch item.kind {
        case .water: return model.water?.done ?? false
        case .steps: return model.steps?.done ?? false
        default: return model.isDone(item)
        }
    }

    private func tint(_ item: WatchSnapshot.Item) -> Color {
        switch item.color {
        case "blue": return .blue
        case "green": return .green
        case "orange": return .orange
        case "mint": return .mint
        case "indigo": return .indigo
        case "purple": return .purple
        case "red": return .red
        case "pink": return .pink
        case "teal": return .teal
        case "yellow": return .yellow
        default: return .accentColor
        }
    }
}

/// Today's medicine doses: a big Taken button each, with Undo.
struct DosesPage: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        List {
            ForEach(model.doses) { dose in
                VStack(alignment: .leading, spacing: 6) {
                    Text(dose.name).font(.headline)
                    Text(dose.due.formatted(date: .omitted, time: .shortened))
                        .font(.footnote)
                        .foregroundStyle(dose.state == .overdue ? .orange : .secondary)
                    switch dose.state {
                    case .taken:
                        HStack {
                            Label("Taken", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                            Spacer()
                            Button("Undo") { model.mark(dose, .undoDose) }.font(.footnote)
                        }
                    case .skipped:
                        HStack {
                            Text("Skipped").foregroundStyle(.secondary)
                            Spacer()
                            Button("Undo") { model.mark(dose, .undoDose) }.font(.footnote)
                        }
                    case .upcoming, .overdue:
                        Button {
                            model.mark(dose, .taken)
                        } label: {
                            Text("Taken").font(.headline).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(dose.state == .overdue ? .orange : .accentColor)
                        .accessibilityLabel("Mark \(dose.name) as taken")
                    }
                }
                .padding(.vertical, 4)
            }
            if model.actionsWaiting > 0, !model.phoneReachable {
                Text("Saved on the watch. Your iPhone gets it when it's nearby.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Medicines")
    }
}
