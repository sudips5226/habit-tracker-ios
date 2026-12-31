import SwiftUI
import LocalAuthentication
import HabitCore

/// The period tracker: where the cycle stands, a month calendar, logging and history.
/// Everything here stays on this iPhone unless Apple Health or syncing Cycle is turned on.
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
            .brandBar()
            // A fixed small title: the large one kept switching size while the list measured itself.
            .navigationBarTitleDisplayMode(.inline)
            .settingsButton()
            .toolbar {
                if !needsUnlock {
                    ToolbarItem(placement: .topBarLeading) {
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
        .overlay(alignment: .bottom) {
            if let offer = model.cycleUndo, !needsUnlock {
                undoBar(offer)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: model.cycleUndo?.id)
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

    /// Shown for a few seconds after logging or removing a period, so a wrong tap is easy to take back.
    private func undoBar(_ offer: AppModel.CycleUndoOffer) -> some View {
        HStack {
            Text(offer.message)
                .font(.subheadline)
            Spacer()
            Button("Undo") { model.undoCycleChange() }
                .font(.subheadline.weight(.semibold))
                .tint(.pink)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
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
                Text((stats.basisText.map { $0 + "\n\n" } ?? "") + "Predictions are estimates from your history, ovulation tests and temperatures. They aren't medical advice and can't be used as birth control. Your cycle data stays on this iPhone unless you turn on Apple Health in cycle settings, or sync it, locked, with your other phone.")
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
                if let early = stats.nextEarliest, let late = stats.nextLatest, stats.currentPeriod == nil {
                    Text("Next period \(Self.shortDate(early)) to \(Self.shortDate(late))")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if let ov = stats.ovulationDay {
                    Text(ovulationText(ov, stats.ovulationBasis))
                        .font(.subheadline).foregroundStyle(.teal)
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private func ovulationText(_ day: String, _ basis: OvulationBasis) -> String {
        let date = Self.shortDate(day)
        let past = day < model.today
        switch basis {
        case .lhTest: return past ? "Ovulated around \(date), from your test" : "Ovulation around \(date), from your test"
        case .temperature: return "Ovulated around \(date), from your temperature"
        case .estimate: return past ? "Ovulation was likely around \(date)" : "Ovulation likely around \(date)"
        }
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
                legendItem(Circle().fill(Color.teal.opacity(0.3)), "Fertile")
                legendItem(Circle().fill(Color.teal), "Ovulation")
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
        var ovulations: Set<String> = cycle.showFertileWindow ? Set(stats.foundOvulations.keys) : []
        if cycle.showFertileWindow, let ov = stats.ovulationDay { ovulations.insert(ov) }
        let entries = Dictionary(cycle.days.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        let rows = weeks
        return VStack(spacing: 8) {
            HStack {
                Button { shift(-1) } label: { Image(systemName: "chevron.left").padding(6) }
                    .accessibilityLabel("Previous month")
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year()))
                    .font(.headline)
                Spacer()
                Button { shift(1) } label: { Image(systemName: "chevron.right").padding(6) }
                    .accessibilityLabel("Next month")
            }
            .buttonStyle(.borderless)
            // A plain Grid with fixed-height cells: a lazy grid inside a list row keeps
            // re-measuring itself, which made the screen shake.
            Grid(horizontalSpacing: 4, verticalSpacing: 6) {
                GridRow {
                    ForEach(weekdayHeaders.indices, id: \.self) { i in
                        Text(weekdayHeaders[i]).font(.caption2).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                ForEach(rows.indices, id: \.self) { r in
                    GridRow {
                        ForEach(0..<7, id: \.self) { c in
                            if let day = rows[r][c] {
                                dayCell(day, entry: entries[day], predicted: predicted.contains(day),
                                        fertile: fertile.contains(day), ovulation: ovulations.contains(day))
                            } else {
                                Color.clear.frame(maxWidth: .infinity).frame(height: 36)
                            }
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func dayCell(_ day: String, entry: CycleDay?, predicted: Bool, fertile: Bool, ovulation: Bool) -> some View {
        let flow = entry?.flow
        let number = Int(day.suffix(2)) ?? 0
        let isFuture = day > today
        return Button {
            onTap(day)
        } label: {
            ZStack {
                if let flow {
                    Circle().fill(Color.pink.opacity(flow == .spotting ? 0.35 : flow == .light ? 0.6 : 1))
                } else if predicted {
                    Circle().strokeBorder(Color.pink, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
                } else if ovulation {
                    Circle().fill(Color.teal)
                } else if fertile {
                    Circle().fill(Color.teal.opacity(0.3))
                }
                if day == today {
                    Circle().strokeBorder(Color.primary, lineWidth: 2)
                }
                Text("\(number)")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(textColor(flow: flow, ovulation: ovulation && flow == nil && !predicted, future: isFuture))
                if let entry, entry.flow == nil, !entry.isEmpty {
                    Circle().fill(Color.pink).frame(width: 4, height: 4).offset(y: 13)
                }
            }
            .frame(width: 36, height: 36)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
        .accessibilityLabel(accessibility(day, flow: flow, predicted: predicted, fertile: fertile, ovulation: ovulation))
    }

    private func textColor(flow: Flow?, ovulation: Bool, future: Bool) -> Color {
        if let flow { return flow == .spotting ? .primary : .white }
        if ovulation { return .white }
        return future ? .secondary : .primary
    }

    private func accessibility(_ day: String, flow: Flow?, predicted: Bool, fertile: Bool, ovulation: Bool) -> String {
        var parts = [CycleView.shortDate(day)]
        if let flow { parts.append("\(flow.label) flow") }
        else if predicted { parts.append("period expected") }
        else if ovulation { parts.append("ovulation, estimate") }
        else if fertile { parts.append("fertile window estimate") }
        return parts.joined(separator: ", ")
    }

    private var weekdayHeaders: [String] {
        let symbols = calendar.veryShortWeekdaySymbols
        return (0..<7).map { symbols[(calendar.firstWeekday - 1 + $0) % 7] }
    }

    /// The month's days in weeks of seven, padded with nils so each lands under its weekday.
    private var weeks: [[String?]] {
        guard let interval = calendar.dateInterval(of: .month, for: month),
              let count = calendar.range(of: .day, in: .month, for: month)?.count else { return [] }
        let first = interval.start
        let lead = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        var cells: [String?] = Array(repeating: nil, count: lead)
        let firstKey = DayKey.key(for: first)
        for i in 0..<count { cells.append(DayKey.adding(i, to: firstKey)) }
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<($0 + 7)]) }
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
    @State private var lhTest: LHTest?
    @State private var temperature = ""
    @State private var loaded = false
    @State private var confirmRemove = false

    private func chip(_ s: CycleSymptom) -> some View {
        let on = symptoms.contains(s)
        return Button {
            if on { symptoms.remove(s) } else { symptoms.insert(s) }
        } label: {
            Text(s.label)
                .font(.subheadline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(on ? Color.pink.opacity(0.2) : Color.secondary.opacity(0.12), in: Capsule())
                .overlay(Capsule().strokeBorder(on ? Color.pink : .clear))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var parsedTemperature: Double? {
        let t = Double(temperature.replacingOccurrences(of: ",", with: "."))
        guard let t, (34...43).contains(t) else { return nil }
        return t
    }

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
                    let all = CycleSymptom.allCases
                    Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                        ForEach(Array(stride(from: 0, to: all.count, by: 2)), id: \.self) { i in
                            GridRow {
                                chip(all[i])
                                if i + 1 < all.count { chip(all[i + 1]) } else { Color.clear }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section {
                    Picker("Ovulation test", selection: $lhTest) {
                        Text("Not taken").tag(LHTest?.none)
                        ForEach(LHTest.allCases, id: \.self) { t in
                            Text(t.label).tag(LHTest?.some(t))
                        }
                    }
                    HStack {
                        Text("Temperature on waking")
                        Spacer()
                        TextField("°C", text: $temperature)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                    }
                } header: {
                    Text("Ovulation signs")
                } footer: {
                    Text("Optional. A positive test or a temperature that rises and stays up helps the app find your ovulation day. With Apple Health sync on, tests and temperatures from Health are used too.")
                }
                Section("Note") {
                    TextField("Anything to remember", text: $note, axis: .vertical)
                        .lineLimit(2...5)
                }
                if let period = model.cycle.period(containing: day) {
                    Section {
                        Button("Remove this period", role: .destructive) { confirmRemove = true }
                    } footer: {
                        Text("For a period logged by mistake. Clears flow from \(Self.range(period)). Symptoms, notes, tests and temperatures stay.")
                    }
                    .confirmationDialog("Remove the period from \(Self.range(period))?",
                                        isPresented: $confirmRemove, titleVisibility: .visible) {
                        Button("Remove period", role: .destructive) {
                            model.removePeriod(containing: day)
                            dismiss()
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text((model.cycle.syncHealth
                              ? "The days \(model.displayName) saved to Apple Health are removed there too. Days added in Health another way stay in Health, but \(model.displayName) won't use them. "
                              : "") + "You can undo this for a few seconds after.")
                    }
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
                                                   source: flow == model.cycle.entry(day)?.flow ? source : .app,
                                                   lhTest: lhTest, temperature: parsedTemperature))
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
                    lhTest = e.lhTest
                    temperature = e.temperature.map { String(format: "%.2f", $0) } ?? ""
                }
            }
        }
        .presentationDetents([.large])
    }

    static func range(_ p: Period) -> String {
        p.start == p.end ? CycleView.shortDate(p.start) : "\(CycleView.shortDate(p.start)) to \(CycleView.shortDate(p.end))"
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
                Text("An estimate from your cycles, ovulation tests and temperatures. It can't tell you when it's safe to have sex without contraception.")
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
                Text("With Health sync on, period days you log here are saved to Apple Health. Period days, ovulation tests, basal body temperature and Apple Watch's overnight wrist temperature are read from Health to improve predictions. It's off unless you turn it on.")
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
