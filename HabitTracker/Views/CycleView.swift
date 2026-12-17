import SwiftUI
import LocalAuthentication
import HabitCore

/// The period tracker: where the cycle stands, a month calendar, logging and history.
/// Everything here stays on this iPhone unless Apple Health sync is turned on.
struct CycleView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var unlocked = false
    @State private var logDay: String?
    @State private var showStartPicker = false
    @State private var month: Date = Date()

    private var needsUnlock: Bool {
        model.cycle.requireFaceID && !unlocked && !AppModel.isScreenshotMode
    }

    var body: some View {
        NavigationStack {
            Group {
                if needsUnlock {
                    lockedView
                } else {
                    content
                }
            }
            .navigationTitle("Cycle")
            .toolbar {
                if !needsUnlock {
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationLink {
                            CycleSettingsView()
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                        }
                        .accessibilityLabel("Cycle settings")
                    }
                }
            }
        }
        .sheet(item: Binding(get: { logDay.map(DayID.init) }, set: { logDay = $0?.day })) { id in
            DayLogSheet(day: id.day)
        }
        .sheet(isPresented: $showStartPicker) {
            StartDateSheet()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { unlocked = false }
        }
    }

    struct DayID: Identifiable {
        let day: String
        var id: String { day }
    }

    // MARK: Lock

    private var lockedView: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.fill")
                .font(.system(size: 44))
                .foregroundStyle(.pink)
            Text("Cycle is locked")
                .font(.title3.weight(.semibold))
            Button("Unlock") { unlock() }
                .buttonStyle(.borderedProminent)
                .tint(.pink)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { unlock() }
    }

    private func unlock() {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // No passcode on this iPhone, so there's nothing to check against.
            unlocked = true
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock your cycle data") { ok, _ in
            Task { @MainActor in unlocked = ok }
        }
    }

    // MARK: Content

    private var content: some View {
        let stats = model.cycleStats
        return List {
            Section {
                statusCard(stats)
            }
            Section {
                periodButtons(stats)
                Button {
                    logDay = model.today
                } label: {
                    Label("Log today", systemImage: "square.and.pencil")
                }
            }
            Section {
                MonthCalendar(month: $month, stats: stats, cycle: model.cycle, today: model.today) { day in
                    if day <= model.today { logDay = day }
                }
            } footer: {
                legend
            }
            historySection(stats)
            if let message = model.cycleMessage {
                Section { Text(message).foregroundStyle(.secondary) }
            }
            Section {
            } footer: {
                Text("Predictions are estimates from what you log. They aren't medical advice and can't be used as birth control. Your cycle data stays on this iPhone unless you turn on Apple Health in cycle settings.")
            }
        }
    }

    private func statusCard(_ stats: CycleStats) -> some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().stroke(Color.pink.opacity(0.18), lineWidth: 8)
                Circle()
                    .trim(from: 0, to: ringFraction(stats))
                    .stroke(Color.pink, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text(stats.cycleDay.map { "\($0)" } ?? "–")
                        .font(.title2.weight(.bold).monospacedDigit())
                    Text("day").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 76, height: 76)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(stats.headline)
                    .font(.headline)
                if let sub = stats.subline {
                    Text(sub).font(.subheadline).foregroundStyle(.secondary)
                }
                if let next = stats.nextStart, stats.currentPeriod == nil {
                    Text("Next period around \(Self.shortDate(next))")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private func ringFraction(_ stats: CycleStats) -> Double {
        guard let d = stats.cycleDay, stats.averageCycle > 0 else { return 0.001 }
        return min(max(Double(d) / Double(stats.averageCycle), 0.001), 1)
    }

    @ViewBuilder
    private func periodButtons(_ stats: CycleStats) -> some View {
        if stats.currentPeriod != nil {
            Button {
                model.endPeriod(on: model.today)
            } label: {
                Label("My period ended", systemImage: "drop")
            }
        } else {
            Button {
                model.startPeriod(on: model.today)
            } label: {
                Label("My period started today", systemImage: "drop.fill")
                    .foregroundStyle(.pink)
            }
        }
        Button {
            showStartPicker = true
        } label: {
            Label("It started on another day", systemImage: "calendar")
        }
    }

    private var legend: some View {
        HStack(spacing: 14) {
            legendItem(Circle().fill(Color.pink), "Period")
            legendItem(Circle().strokeBorder(Color.pink, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2])), "Expected")
            if model.cycle.showFertileWindow {
                legendItem(Circle().fill(Color.teal.opacity(0.3)), "Fertile (estimate)")
            }
        }
        .font(.caption)
    }

    private func legendItem(_ shape: some View, _ text: String) -> some View {
        HStack(spacing: 4) {
            shape.frame(width: 10, height: 10)
            Text(text)
        }
    }

    @ViewBuilder
    private func historySection(_ stats: CycleStats) -> some View {
        if !stats.periods.isEmpty {
            Section {
                HStack {
                    averageCell("Cycle", stats.learned ? "\(stats.averageCycle) days" : "–")
                    Divider()
                    averageCell("Period", "\(stats.averagePeriod) days")
                }
                ForEach(stats.periods.suffix(6).reversed(), id: \.start) { period in
                    HStack {
                        Text(Self.shortDate(period.start))
                        Spacer()
                        Text(period.length() == 1 ? "1 day" : "\(period.length()) days")
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("History")
            } footer: {
                if !stats.learned {
                    Text("Averages use your settings until you've logged two periods.")
                }
            }
        }
    }

    private func averageCell(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline.monospacedDigit())
            Text("Average \(title.lowercased())").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    static func shortDate(_ day: String) -> String {
        guard let date = DayKey.date(for: day) else { return day }
        return date.formatted(.dateTime.day().month(.abbreviated))
    }
}

// MARK: - Month calendar

struct MonthCalendar: View {
    @Binding var month: Date
    let stats: CycleStats
    let cycle: CycleData
    let today: String
    let onTap: (String) -> Void

    private var calendar: Calendar { .current }

    var body: some View {
        let predicted = Set(stats.predictedPeriod())
        let fertile = cycle.showFertileWindow ? Set(stats.fertileWindow()) : []
        VStack(spacing: 8) {
            HStack {
                Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel("Previous month")
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year()))
                    .font(.headline)
                Spacer()
                Button { shift(1) } label: { Image(systemName: "chevron.right") }
                    .accessibilityLabel("Next month")
            }
            .buttonStyle(.borderless)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                ForEach(weekdayHeaders, id: \.self) { s in
                    Text(s).font(.caption2).foregroundStyle(.secondary)
                }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    if let day {
                        dayCell(day, predicted: predicted.contains(day), fertile: fertile.contains(day))
                    } else {
                        Color.clear.frame(height: 36)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func dayCell(_ day: String, predicted: Bool, fertile: Bool) -> some View {
        let entry = cycle.entry(day)
        let flow = entry?.flow
        let number = DayKey.date(for: day).map { calendar.component(.day, from: $0) } ?? 0
        let isFuture = day > today
        return Button {
            onTap(day)
        } label: {
            ZStack {
                if let flow {
                    Circle().fill(Color.pink.opacity(flow == .spotting ? 0.35 : flow == .light ? 0.6 : 1))
                } else if predicted {
                    Circle().strokeBorder(Color.pink, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
                } else if fertile {
                    Circle().fill(Color.teal.opacity(0.3))
                }
                if day == today {
                    Circle().strokeBorder(Color.primary, lineWidth: 2)
                }
                Text("\(number)")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(flow.map { $0 == .spotting ? Color.primary : Color.white } ?? (isFuture ? Color.secondary : Color.primary))
                if let entry, entry.flow == nil, !entry.isEmpty {
                    Circle().fill(Color.pink).frame(width: 4, height: 4).offset(y: 13)
                }
            }
            .frame(height: 36)
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
        .accessibilityLabel(accessibility(day, flow: flow, predicted: predicted, fertile: fertile))
    }

    private func accessibility(_ day: String, flow: Flow?, predicted: Bool, fertile: Bool) -> String {
        var parts = [CycleView.shortDate(day)]
        if let flow { parts.append("\(flow.label) flow") }
        else if predicted { parts.append("period expected") }
        else if fertile { parts.append("fertile window estimate") }
        return parts.joined(separator: ", ")
    }

    private var weekdayHeaders: [String] {
        let symbols = calendar.veryShortWeekdaySymbols
        return (0..<7).map { symbols[(calendar.firstWeekday - 1 + $0) % 7] }
    }

    /// Day keys for the month, padded with nils so the first lands under its weekday.
    private var cells: [String?] {
        guard let interval = calendar.dateInterval(of: .month, for: month),
              let count = calendar.range(of: .day, in: .month, for: month)?.count else { return [] }
        let first = interval.start
        let lead = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        var out: [String?] = Array(repeating: nil, count: lead)
        let firstKey = DayKey.key(for: first)
        for i in 0..<count { out.append(DayKey.adding(i, to: firstKey)) }
        return out
    }

    private func shift(_ by: Int) {
        if let d = calendar.date(byAdding: .month, value: by, to: month) { month = d }
    }
}

// MARK: - Logging a day

struct DayLogSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let day: String
    @State private var flow: Flow?
    @State private var symptoms: Set<CycleSymptom> = []
    @State private var note = ""
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Flow") {
                    Picker("Flow", selection: $flow) {
                        Text("None").tag(Flow?.none)
                        ForEach(Flow.allCases, id: \.self) { f in
                            Text(f.label).tag(Flow?.some(f))
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Section("How you feel") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
                        ForEach(CycleSymptom.allCases, id: \.self) { s in
                            let on = symptoms.contains(s)
                            Button {
                                if on { symptoms.remove(s) } else { symptoms.insert(s) }
                            } label: {
                                Text(s.label)
                                    .font(.subheadline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(on ? Color.pink.opacity(0.2) : Color.secondary.opacity(0.12),
                                                in: Capsule())
                                    .overlay(Capsule().strokeBorder(on ? Color.pink : .clear))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section("Note") {
                    TextField("Anything to remember", text: $note, axis: .vertical)
                        .lineLimit(2...5)
                }
            }
            .navigationTitle(day == model.today ? "Today" : CycleView.shortDate(day))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let source = model.cycle.entry(day)?.source ?? .app
                        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
                        model.setCycleDay(CycleDay(day: day, flow: flow, symptoms: symptoms,
                                                   note: trimmed.isEmpty ? nil : trimmed,
                                                   source: flow == model.cycle.entry(day)?.flow ? source : .app))
                        dismiss()
                    }
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                if let e = model.cycle.entry(day) {
                    flow = e.flow
                    symptoms = e.symptoms
                    note = e.note ?? ""
                }
            }
        }
        .presentationDetents([.large])
    }
}

/// Picks the day a period started when it wasn't logged on the day.
struct StartDateSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Started on", selection: $date, in: ...Date(), displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .tint(.pink)
            }
            .navigationTitle("Period started")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        model.startPeriod(on: DayKey.key(for: date))
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.large])
    }
}

// MARK: - Settings

struct CycleSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmDelete = false
    @State private var healthBusy = false

    var body: some View {
        Form {
            Section {
                Stepper("Cycle length: \(model.cycle.typicalCycleLength) days",
                        value: binding(\.typicalCycleLength), in: 20...45)
                Stepper("Period length: \(model.cycle.typicalPeriodLength) days",
                        value: binding(\.typicalPeriodLength), in: 2...10)
            } header: {
                Text("Usual lengths")
            } footer: {
                Text("Used for predictions until you've logged two periods. After that, the app uses your own average.")
            }
            Section {
                Toggle("Show fertile window", isOn: binding(\.showFertileWindow))
            } footer: {
                Text("A rough estimate from your average cycle. It can't tell you when it's safe to have sex without contraception.")
            }
            Section {
                Toggle("Remind me before my period", isOn: Binding(
                    get: { model.cycle.remindBeforePeriod },
                    set: { on in Task { await model.setPeriodReminder(on) } }))
                if model.cycle.remindBeforePeriod {
                    Stepper("\(model.cycle.remindDaysBefore) days before",
                            value: binding(\.remindDaysBefore), in: 1...7)
                }
            } footer: {
                Text("The notification just says \"Cycle\" on the lock screen.")
            }
            Section {
                Toggle("Lock with Face ID", isOn: binding(\.requireFaceID))
                Toggle("Sync with Apple Health", isOn: Binding(
                    get: { model.cycle.syncHealth },
                    set: { on in
                        healthBusy = true
                        Task {
                            await model.setCycleHealthSync(on)
                            healthBusy = false
                        }
                    }))
                .disabled(healthBusy)
            } header: {
                Text("Privacy")
            } footer: {
                Text("With Health sync on, period days you log here are saved to Apple Health, and period days in Health show here. It's off unless you turn it on.")
            }
            if let message = model.cycleMessage {
                Section { Text(message).foregroundStyle(.secondary) }
            }
            Section {
                Button("Delete all cycle data", role: .destructive) { confirmDelete = true }
            } footer: {
                Text("Removes every period day, symptom and note from this app. Anything already in Apple Health stays there.")
            }
        }
        .navigationTitle("Cycle settings")
        .confirmationDialog("Delete all cycle data?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete all cycle data", role: .destructive) { model.deleteAllCycleData() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone, unless you have a backup file.")
        }
    }

    private func binding<T>(_ path: WritableKeyPath<CycleData, T>) -> Binding<T> {
        Binding(get: { model.cycle[keyPath: path] },
                set: { value in model.updateCycle { $0[keyPath: path] = value } })
    }
}
