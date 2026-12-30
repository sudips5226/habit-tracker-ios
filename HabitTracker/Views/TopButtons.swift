import SwiftUI
import HabitCore

/// The gear at the top right of every tab, which opens Settings as a sheet (Dec 30, 2026:
/// Settings left the tab bar). It sits rightmost, so a tab's + goes to its left.
struct SettingsButton: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Button { model.showSettings = true } label: {
            Image(systemName: "gearshape").foregroundStyle(.white)
        }
        .accessibilityLabel("Settings")
    }
}

extension View {
    /// Adds the Settings gear to a tab's navigation bar.
    func settingsButton() -> some View {
        toolbar {
            ToolbarItem(placement: .topBarTrailing) { SettingsButton() }
        }
    }
}

/// The + menu's Medicine choice: from a photo of the pack, or typed in.
struct AddMedicineSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var way: Way?

    enum Way { case photo, typed }

    var body: some View {
        switch way {
        case .photo:
            NavigationStack { PackPhotoFlow() }
        case .typed:
            NavigationStack {
                MedicineEditor(medicine: Medicine(name: "", times: [TimeOfDay(8)], startDay: model.today), isNew: true)
            }
        case nil:
            NavigationStack {
                List {
                    Section {
                        Button("Take or pick a photo of the pack", systemImage: "camera") { way = .photo }
                        Button("Type it in", systemImage: "keyboard") { way = .typed }
                    } footer: {
                        Text("Tinystride records what you enter and when you mark a dose. It doesn't give dose advice.")
                    }
                }
                .navigationTitle("Add a medicine")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            }
            .presentationDetents([.medium, .large])
        }
    }
}
