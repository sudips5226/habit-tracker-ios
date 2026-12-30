import SwiftUI
import HabitCore

/// Pick medicines and send them as a .tinystride file, for example on WhatsApp.
struct ShareMedicinesSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<UUID> = []
    @State private var fileURL: URL?

    private var medicines: [Medicine] { model.medicines.current(today: model.today) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(medicines) { m in
                        Button {
                            if picked.contains(m.id) { picked.remove(m.id) } else { picked.insert(m.id) }
                            fileURL = nil
                        } label: {
                            HStack {
                                Image(systemName: picked.contains(m.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(picked.contains(m.id) ? Color.accentColor : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.name).foregroundStyle(.primary)
                                    Text(summary(m)).font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .accessibilityAddTraits(picked.contains(m.id) ? .isSelected : [])
                    }
                } footer: {
                    Text("The file holds each medicine's name, dose, unit, times, days and course. It doesn't hold what you marked, your stock or anything else. The person who opens it checks each medicine before it's added on their phone.")
                }
                Section {
                    if let fileURL {
                        ShareLink(item: fileURL) {
                            Label("Send the file", systemImage: "square.and.arrow.up")
                        }
                    } else {
                        Button("Make the file", systemImage: "doc") { makeFile() }
                            .disabled(picked.isEmpty)
                    }
                }
            }
            .navigationTitle("Share medicines")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func summary(_ m: Medicine) -> String {
        var parts = [m.amount(m.perDose), m.times.map { MedicineData.clock($0) }.joined(separator: ", ")]
        if let days = m.courseDays { parts.append("\(days)-day course") }
        return parts.joined(separator: " · ")
    }

    private func makeFile() {
        let chosen = medicines.filter { picked.contains($0.id) }
        guard let data = try? MedicineShare.data(for: chosen) else { return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Share", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(MedicineShare.fileName(from: model.data.buddy.displayName))
        do {
            try data.write(to: url, options: .completeFileProtection)
            fileURL = url
        } catch {
            fileURL = nil
        }
    }
}

/// What a shared medicine file holds. Nothing is saved until each medicine is checked
/// in the usual form; reminders start only then.
struct ImportMedicinesSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var checking: Medicine?
    @State private var added: Set<UUID> = []

    private var items: [Medicine] { model.importedMedicines ?? [] }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(items) { m in
                        Button { checking = m } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(m.name).font(.headline).foregroundStyle(.primary)
                                    Spacer()
                                    if added.contains(m.id) {
                                        Label("Added", systemImage: "checkmark.circle.fill")
                                            .labelStyle(.iconOnly).foregroundStyle(.green)
                                    } else {
                                        Text("Check").font(.subheadline.weight(.medium)).foregroundStyle(Color.accentColor)
                                    }
                                }
                                Text(summary(m)).font(.subheadline).foregroundStyle(.secondary)
                                if let mine = MedicineShare.existing(m, in: model.medicines), !added.contains(m.id) {
                                    Text("You already have \(mine.name). Adding this makes a second one.")
                                        .font(.footnote).foregroundStyle(.orange)
                                }
                            }
                        }
                        .disabled(added.contains(m.id))
                    }
                } header: {
                    Text("In this file")
                } footer: {
                    Text("Tap each medicine to check its dose, times and course, then save it. Nothing is added and no reminders start until you do. Tinystride doesn't give dose advice; follow what your doctor or the label says.")
                }
            }
            .navigationTitle("Medicines to add")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(added.isEmpty ? "Cancel" : "Done") { dismiss() }
                }
            }
            .sheet(item: $checking) { m in
                NavigationStack {
                    MedicineEditor(medicine: m) { added.insert(m.id) }
                }
            }
        }
        .interactiveDismissDisabled(checking != nil)
    }

    private func summary(_ m: Medicine) -> String {
        var parts = [m.amount(m.perDose), m.times.map { MedicineData.clock($0) }.joined(separator: ", ")]
        if let days = m.courseDays, let last = m.lastDay(), let date = DayKey.date(for: last) {
            parts.append("\(days)-day course to \(date.formatted(.dateTime.day().month(.abbreviated)))")
        }
        return parts.joined(separator: " · ")
    }
}
