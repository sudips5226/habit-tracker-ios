import SwiftUI
import HabitCore

// MARK: - Today: one big card per dose

/// Today's doses, shown above the habits. Nothing shows until a medicine is added.
struct TodayDosesSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let doses = model.doses()
        if !doses.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Medicines").font(.headline).padding(.horizontal, 4)
                ForEach(doses) { dose in
                    DoseCard(dose: dose)
                }
            }
            .padding(.bottom, 4)
        }
    }
}

struct DoseCard: View {
    @Environment(AppModel.self) private var model
    let dose: Dose

    private var time: String { dose.due.formatted(date: .omitted, time: .shortened) }
    private var isOverdue: Bool { dose.state == .overdue }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(dose.medicine.name).font(.title3.weight(.semibold))
                    Text([time, dose.medicine.strength].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Menu {
                    switch dose.state {
                    case .taken, .skipped:
                        Button("Undo", systemImage: "arrow.uturn.backward") { model.undoDose(dose) }
                    default:
                        Button("Skip this dose", systemImage: "forward") { model.markDose(dose, .skipped) }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3)
                }
                .accessibilityLabel("More for \(dose.medicine.name) at \(time)")
            }

            switch dose.state {
            case .taken(let at):
                HStack {
                    Label("Taken at \(at.formatted(date: .omitted, time: .shortened))", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Spacer()
                    Button("Undo") { model.undoDose(dose) }
                }
                .font(.subheadline.weight(.medium))
            case .skipped:
                HStack {
                    Label("Skipped", systemImage: "forward.circle").foregroundStyle(.secondary)
                    Spacer()
                    Button("Undo") { model.undoDose(dose) }
                }
                .font(.subheadline.weight(.medium))
            case .upcoming, .overdue, .notMarked:
                if isOverdue {
                    Text("Not marked yet").font(.subheadline.weight(.medium)).foregroundStyle(.orange)
                }
                Button {
                    model.markDose(dose, .taken)
                } label: {
                    Text("Taken")
                        .font(.title3.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.borderedProminent)
                .tint(isOverdue ? .orange : .accentColor)
                .accessibilityLabel("Mark \(dose.medicine.name) at \(time) as taken")
            }

            if model.medicines.isRunningLow(dose.medicine), let text = model.medicines.stockText(dose.medicine) {
                Label("Running low: \(text)", systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(.orange)
            }
        }
        .padding(16)
        .background(isOverdue ? Color.orange.opacity(0.12) : Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(isOverdue ? Color.orange : .clear, lineWidth: 1.5))
        .sensoryFeedback(.success, trigger: dose.state) { _, new in
            if case .taken = new { return true } else { return false }
        }
    }
}

// MARK: - Settings > Medicines

struct MedicinesView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: Medicine?
    @State private var refilling: Medicine?

    var body: some View {
        List {
            Section {
                ForEach(model.medicines.active) { medicine in
                    Button { editing = medicine } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(medicine.name).font(.headline).foregroundStyle(.primary)
                            Text(medicine.times.map { MedicineData.clock($0) }.joined(separator: ", "))
                                .font(.subheadline).foregroundStyle(.secondary)
                            if let stock = model.medicines.stockText(medicine) {
                                Text(stock).font(.footnote)
                                    .foregroundStyle(model.medicines.isRunningLow(medicine) ? .orange : .secondary)
                            }
                        }
                    }
                    .swipeActions {
                        if medicine.stock != nil {
                            Button("Refill") { refilling = medicine }.tint(.blue)
                        }
                    }
                }
                Button("Add a medicine", systemImage: "plus") {
                    editing = Medicine(name: "", times: [TimeOfDay(8)], startDay: model.today)
                }
            } footer: {
                Text("Tinystride records what you enter and when you mark a dose. It doesn't give dose advice. If you miss a dose or aren't sure what to do, ask your doctor or pharmacist.")
            }
        }
        .navigationTitle("Medicines")
        .sheet(item: $editing) { medicine in
            NavigationStack { MedicineEditor(medicine: medicine) }
        }
        .sheet(item: $refilling) { medicine in
            AmountSheet(title: "Add to \(medicine.name)", unit: medicine.unit, initial: 0) { amount in
                model.refill(medicine, adding: amount)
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

    init(medicine: Medicine) {
        _medicine = State(initialValue: medicine)
        _tracksStock = State(initialValue: medicine.stock != nil)
    }

    private var isNew: Bool { !model.medicines.medicines.contains { $0.id == medicine.id } }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $medicine.name)
                TextField("Strength, as on the box (optional)", text: $medicine.strength)
            }

            Section {
                ForEach(medicine.times.indices, id: \.self) { i in
                    DatePicker("Dose \(i + 1)", selection: Binding(get: { medicine.times.indices.contains(i) ? medicine.times[i].date : Date() },
                                                                  set: { if medicine.times.indices.contains(i) { medicine.times[i] = TimeOfDay(date: $0) } }),
                               displayedComponents: .hourAndMinute)
                }
                .onDelete { offsets in
                    if medicine.times.count > offsets.count { medicine.times.remove(atOffsets: offsets) }
                }
                Button("Add a time", systemImage: "plus") {
                    medicine.times.append(TimeOfDay((medicine.times.last?.hour ?? 8) + 4 > 23 ? 21 : (medicine.times.last?.hour ?? 8) + 4))
                }
                WeekdayPicker(selection: $medicine.weekdays)
            } header: {
                Text("When")
            }

            Section {
                Toggle("Count what's left", isOn: $tracksStock)
                if tracksStock {
                    Stepper("\(Format.whole(medicine.stock ?? 0)) \(medicine.unit) left",
                            value: Binding(get: { medicine.stock ?? 0 }, set: { medicine.stock = max($0, 0) }),
                            in: 0...9999)
                    Stepper("\(Format.whole(medicine.perDose)) per dose",
                            value: $medicine.perDose, in: 0.5...20, step: 0.5)
                    TextField("Counted in (tablets, capsules, ml…)", text: $medicine.unit)
                    Stepper("Warn at \(medicine.warnDaysLeft) days left", value: $medicine.warnDaysLeft, in: 1...30)
                }
            } header: {
                Text("Stock")
            } footer: {
                if tracksStock {
                    Text("Each Taken takes \(Format.whole(medicine.perDose)) off the count, and Undo puts it back. Swipe a medicine in the list to add a new box.")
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
                    m.times = Array(Set(m.times)).sorted()
                    if !tracksStock { m.stock = nil } else if m.stock == nil { m.stock = 0 }
                    model.save(m)
                    dismiss()
                }
                .disabled(medicine.name.trimmingCharacters(in: .whitespaces).isEmpty || medicine.times.isEmpty)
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
