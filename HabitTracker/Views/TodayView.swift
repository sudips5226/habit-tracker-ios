import SwiftUI
import HabitCore

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showAddHabit = false
    @State private var showLimit = false
    @State private var showPaywall = false
    @State private var path: [UUID] = []

    private var dateTitle: String {
        let date = DayKey.date(for: model.today) ?? Date()
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        DayHeader(progress: DashboardProgress(model.data, index: model.index, day: model.today),
                                  line: model.dailyLine, note: model.progressNote)
                        VStack(spacing: 12) {
                            if let message = model.saveError {
                                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                            }
                            TodayDosesSection()
                            habits(width: proxy.size.width)
                            BuddyTodaySection()
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, -8)
                        .padding(.bottom, 20)
                    }
                }
                .background(Color(.systemGroupedBackground))
                .refreshable {
                    model.reload()
                    await model.refreshHealth()
                    await model.reschedule()
                    await model.refreshBuddy()
                }
            }
            .navigationTitle("Today")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DayHeader.indigo, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(dateTitle).font(.subheadline.weight(.medium)).foregroundStyle(.white)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Button("Habit", systemImage: "checkmark.circle") {
                            if model.data.canAddCustomHabit { showAddHabit = true } else { showLimit = true }
                        }
                        Button("Medicine", systemImage: "pills") { model.showAddMedicine = true }
                    } label: {
                        Image(systemName: "plus").foregroundStyle(.white)
                    }
                    .accessibilityLabel("Add a habit or a medicine")
                    SettingsButton()
                }
            }
            .onAppear {
                model.startDailyLinesIfNeeded()
                // Screenshot of a habit's history page.
                if AppModel.screenshotScreen == "detail", path.isEmpty, let water = model.data.habit(.water) {
                    path = [water.id]
                }
            }
            .navigationDestination(for: UUID.self) { id in
                if let habit = model.habit(id) {
                    HabitDetailView(habitID: habit.id)
                }
            }
            .sheet(isPresented: $showAddHabit) {
                AddHabitView()
            }
            .sheet(isPresented: $showPaywall) {
                NavigationStack { PaywallView() }
            }
            .alert("Three custom habits in the free version", isPresented: $showLimit) {
                Button("See Pro") { showPaywall = true }
                Button("OK", role: .cancel) {}
            } message: {
                Text("Pro removes the limit. You can also archive a habit from its History page to make room.")
            }
        }
    }

    /// Pair steps and hydration on the default layout. Leave custom orders intact.
    private var dashboardOrder: [Habit] {
        var items = model.habits
        if let water = items.firstIndex(where: { $0.kind == .water && $0.order == 3 }),
           items.first?.kind == .steps, items.first?.order == 0, water > 1 {
            let item = items.remove(at: water)
            items.insert(item, at: 1)
        }
        return items
    }

    @ViewBuilder private func habits(width: CGFloat) -> some View {
        let items = dashboardOrder
        let columns = width < 355 || typeSize > .xLarge ? 1 : 2
        if items.isEmpty {
            ContentUnavailableView("No habits on", systemImage: "checklist",
                                    description: Text("Turn habits on in Settings, or add your own."))
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top),
                                     count: columns), spacing: 10) {
                ForEach(items) { habit in
                    HabitCard(habit: habit) { path.append(habit.id) }
                }
            }
        }
    }
}

private struct DayHeader: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    let progress: DashboardProgress
    let line: String?
    let note: String?
    static let indigo = Brand.indigo

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
                                                      : AnyLayout(HStackLayout(spacing: 16))
            layout {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Today").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    if let line {
                        Text("DAILY LINE").font(.caption2.bold()).tracking(1.1).opacity(0.82)
                        Text(line).font(.headline).fixedSize(horizontal: false, vertical: true)
                    }
                    if progress.planned == 0 {
                        Text(progress.resting > 0 ? "Rest day" : "Nothing planned yet").font(.subheadline)
                    } else if progress.resting > 0 {
                        Text("\(progress.resting) resting today").font(.subheadline)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if progress.planned > 0 {
                    ring
                }
            }
            if let note {
                HStack(spacing: 10) {
                    Image(systemName: "flame.fill").foregroundStyle(.yellow).accessibilityHidden(true)
                    Text(note).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 15))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.top, 4)
        .padding(.bottom, 24)
        .background(Brand.gradient)
    }

    @ViewBuilder private var ring: some View {
        if typeSize.isAccessibilitySize {
            Text("\(progress.done) of \(progress.planned) done").font(.headline)
            ProgressView(value: progress.fraction).tint(.white)
        } else {
            ZStack {
                Circle().stroke(.white.opacity(0.27), lineWidth: 10)
                Circle().trim(from: 0, to: progress.fraction)
                    .stroke(.white, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: progress.fraction)
                VStack(spacing: 0) {
                    Text("\(progress.done)/\(progress.planned)")
                        .font(.title2.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.55)
                    Text("done").font(.caption.weight(.medium))
                }
                .padding(9)
            }
            .frame(width: 88, height: 88).padding(6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(progress.done) of \(progress.planned) habits done")
        }
    }
}
