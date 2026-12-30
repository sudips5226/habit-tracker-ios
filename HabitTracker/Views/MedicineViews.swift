import SwiftUI
import PhotosUI
import HabitCore

/// Keep outstanding doses visible and separate from the habit score.
struct TodayDosesSection: View {
    @Environment(AppModel.self) private var model

    /// Today shows doses that are past their time and not marked, and (the main chat's
    /// suggestion, Dec 30, 2026) one due within this many minutes, so it can be ticked there.
    /// Set to nil to show missed doses only. Everything else is on the Medicines tab.
    static let dueSoonMinutes: Int? = 30

    var body: some View {
        if !model.medicines.current(today: model.today).isEmpty {
            TimelineView(.everyMinute) { context in
                let doses = model.medicines.doses(on: model.today, now: context.date)
                let shown = doses.filter { show($0, now: context.date) }
                let marked = doses.filter { recorded($0) }.count
                VStack(spacing: 8) {
                    ForEach(shown) { dose in DoseCard(dose: dose) }
                    if !doses.isEmpty {
                        Button { model.tab = 5 } label: {
                            HStack {
                                Label("\(marked) of \(doses.count) dose\(doses.count == 1 ? "" : "s") marked today", systemImage: "pills")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                            }
                            .padding(12)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the Medicines tab")
                    }
                }
            }
        }
    }

    private func show(_ dose: Dose, now: Date) -> Bool {
        switch dose.state {
        case .overdue: return true
        case .upcoming:
            guard let window = Self.dueSoonMinutes else { return false }
            return dose.due.timeIntervalSince(now) <= Double(window * 60)
        default: return false
        }
    }

    private func recorded(_ dose: Dose) -> Bool {
        switch dose.state {
        case .taken, .skipped: return true
        default: return false
        }
    }
}

private struct DoseCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let dose: Dose
    private var time: String { dose.due.formatted(date: .omitted, time: .shortened) }
    private var isOverdue: Bool { dose.state == .overdue }
    private var low: Bool { model.medicines.isRunningLow(dose.medicine, today: model.today) }
    private var title: String { dose.medicine.name }

    var body: some View {
        let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                         : AnyLayout(HStackLayout(spacing: 8))
        VStack(alignment: .leading, spacing: 6) {
            layout {
                HStack(spacing: 9) {
                    if !typeSize.isAccessibilitySize {
                        Image(systemName: "capsule")
                            .font(.title3.bold()).foregroundStyle(Color.accentColor)
                            .frame(width: 40, height: 40)
                            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 13))
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.headline).fixedSize(horizontal: false, vertical: true)
                        Text(subtitle).font(.footnote).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        stateLabel
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                actions
            }
            if low, let text = model.medicines.stockText(dose.medicine) {
                Label("Running low: \(text)", systemImage: "exclamationmark.triangle")
                    .font(.footnote.weight(.medium)).foregroundStyle(.orange)
            }
        }
        .padding(13)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(isOverdue ? Color.orange : Color.accentColor.opacity(0.12)))
        .shadow(color: .black.opacity(0.04), radius: 5, y: 2)
        .sensoryFeedback(.success, trigger: dose.state) { _, new in
            if case .taken = new { return true } else { return false }
        }
    }

    private var subtitle: String {
        var parts = [time]
        if let course = dose.medicine.courseText(on: dose.day) { parts.append(course) }
        if low, let count = dose.medicine.stock { parts.append("\(dose.medicine.amount(count.rounded(.down))) left") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var stateLabel: some View {
        switch dose.state {
        case .taken(let at):
            Text("Taken at \(at.formatted(date: .omitted, time: .shortened))")
                .font(.footnote.bold()).foregroundStyle(.green)
        case .skipped: Text("Skipped").font(.footnote.bold())
        case .overdue: Text("Not marked yet").font(.footnote.bold()).foregroundStyle(.orange)
        case .notMarked: Text("Not marked").font(.footnote)
        case .upcoming: EmptyView()
        }
    }

    @ViewBuilder private var actions: some View {
        switch dose.state {
        case .taken, .skipped:
            Button("Undo") { model.undoDose(dose) }
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel("Undo \(title) at \(time)")
        case .upcoming, .overdue:
            HStack(spacing: 0) {
                Button {
                    model.markDose(dose, .taken)
                } label: {
                    Text("Taken").font(.headline)
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .foregroundStyle(.white)
                        .background(Color(red: 0.405, green: 0.235, blue: 0.855), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Mark \(title) at \(time) as taken")
                Menu {
                    Button("Skip this dose", systemImage: "forward") { model.markDose(dose, .skipped) }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("More for \(title) at \(time)")
            }
            .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
        case .notMarked: EmptyView()
        }
    }
}

// MARK: - Settings > Medicines

struct MedicinesView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: Medicine?
    @State private var refilling: Medicine?
    @State private var addingByPhoto = false
    @State private var sharing = false
    /// On the Medicines tab, today's doses come first.
    var showsToday = false

    var body: some View {
        List {
            if showsToday {
                Section("Today") {
                    TimelineView(.everyMinute) { context in
                        let doses = model.medicines.doses(on: model.today, now: context.date)
                        VStack(spacing: 8) {
                            if doses.isEmpty {
                                Text("No doses planned today.").foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            ForEach(doses) { dose in DoseCard(dose: dose) }
                        }
                        .buttonStyle(.borderless)
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }
            Section {
                ForEach(model.medicines.current(today: model.today)) { medicine in
                    Button { editing = medicine } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(medicine.name).font(.headline).foregroundStyle(.primary)
                            if let course = medicine.courseText(on: model.today) {
                                Text(course).font(.subheadline.weight(.medium)).foregroundStyle(Color.accentColor)
                            } else if medicine.courseDays != nil, medicine.startDay > model.today,
                                      let date = DayKey.date(for: medicine.startDay) {
                                Text("Starts \(date.formatted(.dateTime.day().month(.abbreviated)))")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            Text(medicine.times.map { MedicineData.clock($0) }.joined(separator: ", "))
                                .font(.subheadline).foregroundStyle(.secondary)
                            if !medicine.expiry.isEmpty {
                                Text("Expires \(medicine.expiry)").font(.footnote).foregroundStyle(.secondary)
                            }
                            if let stock = model.medicines.stockText(medicine) {
                                Text(stock).font(.footnote)
                                    .foregroundStyle(model.medicines.isRunningLow(medicine, today: model.today) ? .orange : .secondary)
                            }
                        }
                    }
                    .swipeActions {
                        if medicine.stock != nil {
                            Button("Refill") { refilling = medicine }.tint(.blue)
                        }
                    }
                }
                Button("Add from a photo of the pack", systemImage: "camera") { addingByPhoto = true }
                Button("Type it in", systemImage: "plus") {
                    editing = Medicine(name: "", times: [TimeOfDay(8)], startDay: model.today)
                }
                if !model.medicines.current(today: model.today).isEmpty {
                    Button("Share medicines as a file", systemImage: "square.and.arrow.up") { sharing = true }
                }
            } footer: {
                Text("Tinystride records what you enter and when you mark a dose. It doesn't give dose advice. If you miss a dose or aren't sure what to do, ask your doctor or pharmacist.")
            }

            let finished = model.medicines.finished(today: model.today)
            if !finished.isEmpty {
                Section("Finished") {
                    ForEach(finished) { medicine in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(medicine.name).font(.headline)
                            if let last = medicine.lastDay(), let date = DayKey.date(for: last) {
                                Text("\(medicine.courseDays ?? 0)-day course, ended \(date.formatted(.dateTime.day().month(.abbreviated)))")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions {
                            Button("Start again") {
                                var copy = medicine
                                copy.id = UUID(); copy.startDay = model.today; copy.created = Date()
                                editing = copy
                            }.tint(.accentColor)
                            Button("Extend") { editing = medicine }.tint(.blue)
                        }
                        .contextMenu {
                            Button("Extend the course", systemImage: "calendar.badge.plus") { editing = medicine }
                            Button("Start a new course", systemImage: "arrow.clockwise") {
                                var copy = medicine
                                copy.id = UUID(); copy.startDay = model.today; copy.created = Date()
                                editing = copy
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Medicines")
        .navigationBarTitleDisplayMode(.inline)
        .brandHeader("Medicines", subtitle: "Today's doses, and everything you take.", systemImage: "pills.fill")
        .sheet(item: $editing) { medicine in
            NavigationStack { MedicineEditor(medicine: medicine) }
        }
        .sheet(isPresented: $addingByPhoto) {
            NavigationStack { PackPhotoFlow() }
        }
        .sheet(isPresented: $sharing) { ShareMedicinesSheet() }
        .sheet(item: $refilling) { medicine in
            AmountSheet(title: "Add to \(medicine.name)", unit: medicine.unit, initial: 0) { amount in
                model.refill(medicine, adding: amount)
            }
        }
    }
}

/// The Medicines tab: all of today's doses, then the list. Shown once a medicine is added.
struct MedicinesTab: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            MedicinesView(showsToday: true)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button { model.showAddMedicine = true } label: {
                            Image(systemName: "plus").foregroundStyle(.white)
                        }
                        .accessibilityLabel("Add a medicine")
                        SettingsButton()
                    }
                }
        }
    }
}

struct MedicineEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var medicine: Medicine
    @State private var tracksStock: Bool
    @State private var confirmDelete = false
    /// Nil until the person picks one for a new medicine. Never taken from the pack.
    @State private var dose: Double?
    @State private var expiryNote: String?
    /// Names from the photo that are ticked, in the order ticked; they make up the name.
    @State private var pickedNames: [String]
    /// The unit list's choice; "" means Other, typed into `medicine.unit`.
    @State private var unitChoice: String
    let reading: PackReader.Reading?
    let photo: UIImage?
    /// Called after saving, so a flow that opened the editor can close too.
    var onSaved: (() -> Void)?

    init(medicine: Medicine, isNew: Bool = false, reading: PackReader.Reading? = nil, photo: UIImage? = nil,
         onSaved: (() -> Void)? = nil) {
        _medicine = State(initialValue: medicine)
        _tracksStock = State(initialValue: medicine.stock != nil)
        _dose = State(initialValue: isNew || reading != nil ? nil : medicine.perDose)
        _pickedNames = State(initialValue: reading?.name.map { [$0] } ?? [])
        // A unit typed before the list existed shows as Other, as it was typed.
        _unitChoice = State(initialValue: MedicineUnit.choices.contains(medicine.unit) ? medicine.unit : "")
        self.reading = reading
        self.photo = photo
        self.onSaved = onSaved
    }

    private var isNew: Bool { !model.medicines.medicines.contains { $0.id == medicine.id } }
    static let doseChoices: [Double] = [0.25, 0.5, 1, 1.5, 2, 2.5, 3, 4, 5, 7.5, 10, 15, 20]

    var body: some View {
        Form {
            if let reading { readSection(reading) }

            Section {
                TextField("Name, and strength if you like", text: $medicine.name)
                TextField("Expiry date, MM/YYYY (optional)", text: $medicine.expiry)
                    .keyboardType(.numbersAndPunctuation)
                if reading != nil {
                    ExpiryPhotoButton { found in
                        if let expiry = found.expiry { medicine.expiry = expiry; expiryNote = nil }
                        else { expiryNote = "I couldn't find an expiry date in that photo. You can type it in." }
                    }
                    if let expiryNote { Text(expiryNote).font(.footnote).foregroundStyle(.secondary) }
                }
            } footer: {
                if reading != nil {
                    Text("Only the name is needed. Leave the expiry empty if it's not right. The expiry is taken only from a date marked Exp or Expiry, never the made-on date.")
                }
            }

            Section {
                Picker("Each dose", selection: $dose) {
                    Text("Choose").tag(Double?.none)
                    ForEach(Self.doseChoices, id: \.self) { amount in
                        Text(medicine.amount(amount)).tag(Double?.some(amount))
                    }
                }
                Picker("Counted in", selection: $unitChoice) {
                    ForEach(MedicineUnit.choices, id: \.self) { Text(MedicineUnit.label($0)).tag($0) }
                    Text("Other").tag("")
                }
                .onChange(of: unitChoice) { _, choice in
                    if !choice.isEmpty { medicine.unit = choice }
                    else if MedicineUnit.choices.contains(medicine.unit) { medicine.unit = "" }
                }
                if unitChoice.isEmpty {
                    TextField("Unit, such as scoops", text: $medicine.unit)
                }
            } header: {
                Text("Dose")
            } footer: {
                Text("Set the dose your doctor or the label gives you. Tinystride doesn't suggest one.")
            }

            Section {
                ForEach(medicine.times.indices, id: \.self) { i in
                    DatePicker("Dose \(i + 1)", selection: Binding(get: { medicine.times.indices.contains(i) ? medicine.times[i].date : Date() },
                                                                  set: { if medicine.times.indices.contains(i) { medicine.times[i] = TimeOfDay(date: $0) } }),
                               displayedComponents: .hourAndMinute)
                }
                .onDelete { offsets in
                    medicine.times.remove(atOffsets: offsets)
                }
                Button("Add a time", systemImage: "plus") {
                    let next = (medicine.times.last?.hour ?? 4) + 4
                    medicine.times.append(TimeOfDay(next > 23 ? 21 : next))
                }
                WeekdayPicker(selection: $medicine.weekdays)
            } header: {
                Text("When")
            } footer: {
                if medicine.times.isEmpty { Text("Add at least one time.") }
            }

            Section {
                Picker("Course", selection: Binding(get: { medicine.courseDays != nil },
                                                    set: { medicine.courseDays = $0 ? (medicine.courseDays ?? 5) : nil })) {
                    Text("Ongoing").tag(false)
                    Text("Set number of days").tag(true)
                }
                if let days = medicine.courseDays {
                    Stepper("\(days) day\(days == 1 ? "" : "s")",
                            value: Binding(get: { medicine.courseDays ?? days }, set: { medicine.courseDays = $0 }),
                            in: 1...365)
                    if let last = medicine.lastDay(), let date = DayKey.date(for: last) {
                        LabeledContent("Last day", value: date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                    }
                }
            } header: {
                Text("Prescribed course")
            } footer: {
                if medicine.courseDays != nil {
                    Text("Day 1 is the day you add it, even if some of today's times have passed. Doses and reminders stop after the last day, and the medicine moves to Finished with its history kept. A missed dose doesn't add a day.")
                }
            }

            Section {
                Toggle("Count what's left", isOn: $tracksStock)
                if tracksStock {
                    Stepper("\(medicine.amount((medicine.stock ?? Double(reading?.packCount ?? 0)).rounded())) left",
                            value: Binding(get: { medicine.stock ?? Double(reading?.packCount ?? 0) }, set: { medicine.stock = max($0, 0) }),
                            in: 0...9999)
                    Stepper("Warn at \(medicine.warnDaysLeft) days left", value: $medicine.warnDaysLeft, in: 1...30)
                }
            } header: {
                Text("Stock")
            } footer: {
                if tracksStock {
                    Text("Each Taken takes one dose off the count, and Undo puts it back. Swipe a medicine in the list to add a new box.")
                } else if let count = reading?.packCount {
                    Text("The pack says \(medicine.amount(Double(count))). Turn this on to count them.")
                }
            }

            Section {
                Toggle("Remind me at each dose", isOn: $medicine.remind)
                Picker("Follow-up if not marked", selection: $medicine.followUpMinutes) {
                    ForEach(Medicine.followUpChoices, id: \.self) { m in
                        Text(m < 60 ? "After \(m) min" : "After \(m / 60) h\(m % 60 == 0 ? "" : " \(m % 60) min")").tag(m)
                    }
                }
                Toggle("Hide the name outside the app", isOn: $medicine.hideName)
            } header: {
                Text("Reminders and privacy")
            } footer: {
                Text("After the follow-up time an unmarked dose turns orange and you get one more reminder. With the name hidden, notifications, the lock screen, widgets and the watch say \"Medicine\".")
            }

            if !isNew {
                Section {
                    Button("Delete medicine and its history", role: .destructive) { confirmDelete = true }
                }
            }
        }
        .navigationTitle(isNew ? "New medicine" : medicine.name)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    var m = medicine
                    m.name = m.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    m.expiry = m.expiry.trimmingCharacters(in: .whitespacesAndNewlines)
                    if m.unit.trimmingCharacters(in: .whitespaces).isEmpty { m.unit = "tablets" }
                    if let dose { m.perDose = dose }
                    m.times = Array(Set(m.times)).sorted()
                    if !tracksStock { m.stock = nil } else if m.stock == nil { m.stock = Double(reading?.packCount ?? 0) }
                    model.save(m)
                    dismiss()
                    onSaved?()
                }
                .disabled(medicine.name.trimmingCharacters(in: .whitespaces).isEmpty || medicine.times.isEmpty || dose == nil)
            }
        }
        .confirmationDialog("Delete \(medicine.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                model.deleteMedicine(medicine)
                dismiss()
            }
        } message: {
            Text("This removes the medicine and every dose you marked for it.")
        }
    }
}

extension MedicineEditor {
    @ViewBuilder
    func readSection(_ reading: PackReader.Reading) -> some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                if let photo {
                    Image(uiImage: photo)
                        .resizable().scaledToFill()
                        .frame(width: 72, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .accessibilityHidden(true)
                }
                Text(reading.isEmpty
                     ? "I couldn't read the pack. Type the name below, or try another photo in better light."
                     : "This is what I read from your photo. Check it, and fix anything that's wrong, before you save.")
                    .font(.subheadline)
            }
            let names = ([reading.name].compactMap { $0 } + reading.otherNames)
                .reduce(into: [String]()) { list, n in if !list.contains(n) { list.append(n) } }
            if names.count > 1 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Names on the pack. Tick one or more; they join in the order you tick them.")
                        .font(.footnote).foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(names, id: \.self) { name in
                                let picked = pickedNames.contains(name)
                                Button {
                                    if picked { pickedNames.removeAll { $0 == name } } else { pickedNames.append(name) }
                                    medicine.name = pickedNames.joined(separator: " ")
                                } label: {
                                    Label(name, systemImage: picked ? "checkmark.circle.fill" : "circle")
                                }
                                .buttonStyle(.bordered)
                                .tint(picked ? .accentColor : .secondary)
                                .font(.subheadline)
                                .accessibilityAddTraits(picked ? .isSelected : [])
                            }
                        }
                    }
                }
            }
        } header: {
            Text("From the photo")
        }
    }
}

// MARK: - Add from a photo

/// Take or pick a photo of the strip or box, read it on the phone, then open
/// the editor with what was read. The person sets the dose and times and saves.
struct PackPhotoFlow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var showCamera = false
    @State private var pick: PhotosPickerItem?
    @State private var photo: UIImage?
    @State private var reading: PackReader.Reading?
    @State private var reading_ = false
    @State private var showEditor = false
    @State private var draft = Medicine(name: "", times: [], startDay: "")

    var body: some View {
        List {
            Section {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button("Take a photo", systemImage: "camera") { showCamera = true }
                }
                PhotosPicker(selection: $pick, matching: .images) {
                    Label("Choose a photo", systemImage: "photo.on.rectangle")
                }
            } footer: {
                Text("Hold the strip or box flat, with the name in view and no glare. Shiny foil can be hard to read, so you'll check everything before it's saved. The photo is read on this iPhone and isn't kept.")
            }
            if reading_ {
                Section { HStack { ProgressView(); Text("Reading the pack…") } }
            }
        }
        .navigationTitle("Add from a photo")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in
                showCamera = false
                if let image { Task { await read(image) } }
            }
            .ignoresSafeArea()
        }
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    await read(image)
                }
                pick = nil
            }
        }
        .navigationDestination(isPresented: $showEditor) {
            MedicineEditor(medicine: draft, isNew: true, reading: reading, photo: photo) { dismiss() }
        }
    }

    private func read(_ image: UIImage) async {
        reading_ = true
        let result = await PackScanner.read(image)
        reading_ = false
        photo = image
        reading = result
        // The unit read from the pack picks its entry in the list; the person checks it before saving.
        var m = Medicine(name: result.name ?? "", times: [], startDay: model.today,
                         unit: result.unit.flatMap(MedicineUnit.choice(for:)) ?? "tablets")
        m.stock = nil
        m.expiry = result.expiry ?? ""
        draft = m
        showEditor = true
    }
}

/// The system camera, for one photo.
struct CameraPicker: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(done: @escaping (UIImage?) -> Void) { self.done = done }
        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done(info[.originalImage] as? UIImage)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}

/// A second photo, usually of the side where the expiry date is printed.
struct ExpiryPhotoButton: View {
    let found: (PackReader.Reading) -> Void
    @State private var showCamera = false
    @State private var pick: PhotosPickerItem?
    @State private var busy = false

    var body: some View {
        HStack {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Photo of the expiry date", systemImage: "camera.viewfinder") { showCamera = true }
            } else {
                PhotosPicker(selection: $pick, matching: .images) {
                    Label("Photo of the expiry date", systemImage: "photo")
                }
            }
            if busy { Spacer(); ProgressView() }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in
                showCamera = false
                if let image { Task { await read(image) } }
            }
            .ignoresSafeArea()
        }
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    await read(image)
                }
                pick = nil
            }
        }
    }

    private func read(_ image: UIImage) async {
        busy = true
        let reading = await PackScanner.read(image)
        busy = false
        found(reading)
    }
}
