import SwiftUI
import UniformTypeIdentifiers
import HabitCore

/// Back up everything to a file (Files, iCloud Drive, a computer) and restore it,
/// on this iPhone or a new one. Restoring also reads the CSV export back in.
struct BackupSection: View {
    @Environment(AppModel.self) private var model
    @State private var document: BackupDocument?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var pendingBackup: AppData?
    @State private var alert: AlertText?

    struct AlertText: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    var body: some View {
        Section {
            Button {
                do {
                    document = BackupDocument(data: try Backup.make(model.store.load()))
                    showExporter = true
                } catch {
                    alert = AlertText(title: "Couldn't make the backup", message: error.localizedDescription)
                }
            } label: {
                Label("Back up to a file", systemImage: "externaldrive")
            }
            Button {
                showImporter = true
            } label: {
                Label("Restore from a file", systemImage: "arrow.counterclockwise")
            }
        } header: {
            Text("Backup")
        } footer: {
            Text("Save the backup in Files or iCloud Drive. Restoring a backup replaces what's on this iPhone. Restoring the CSV export only fills in days that have nothing logged.")
        }
        .fileExporter(isPresented: $showExporter, document: document, contentType: .json,
                      defaultFilename: Backup.fileName(day: model.today)) { result in
            if case .failure(let error) = result {
                alert = AlertText(title: "Backup not saved", message: error.localizedDescription)
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json, .commaSeparatedText, .plainText]) { result in
            switch result {
            case .success(let url): open(url)
            case .failure(let error):
                alert = AlertText(title: "Couldn't open the file", message: error.localizedDescription)
            }
        }
        .confirmationDialog(restoreTitle, isPresented: restoreBinding, titleVisibility: .visible) {
            Button("Replace with the backup", role: .destructive) {
                if let backup = pendingBackup {
                    model.restore(backup)
                    Task { await model.refreshHealth() }
                    alert = AlertText(title: "Restored", message: "Your habits, history and reminders are back.")
                }
                pendingBackup = nil
            }
            Button("Cancel", role: .cancel) { pendingBackup = nil }
        } message: {
            Text("This replaces the habits, history and reminders on this iPhone. \(Syncing.shared.isOn ? "The next sync adds back what your other phone has. " : "")Back up first if you might want them.")
        }
        .alert(item: $alert) { a in
            Alert(title: Text(a.title), message: Text(a.message))
        }
    }

    private var restoreBinding: Binding<Bool> {
        Binding(get: { pendingBackup != nil }, set: { if !$0 { pendingBackup = nil } })
    }

    private var restoreTitle: String {
        guard let b = pendingBackup else { return "Restore?" }
        let days = Set(b.logs.map(\.day)).union(b.snapshots.map(\.day)).count
        let habits = b.habits.filter { !$0.archived }.count
        return "Restore \(habits) habits and \(days) days of history?"
    }

    private func open(_ url: URL) {
        do {
            switch try model.readRestoreFile(url) {
            case .backup(let data):
                pendingBackup = data
            case .csv(let text):
                let r = try model.importCSV(text)
                alert = AlertText(title: "History added", message: describe(r))
            }
        } catch Backup.Problem.newerVersion {
            alert = AlertText(title: "Made by a newer version",
                              message: "Update the app, then restore this backup.")
        } catch Backup.Problem.notABackup {
            alert = AlertText(title: "Not a backup",
                              message: "Pick a backup file or the CSV export from this app.")
        } catch {
            alert = AlertText(title: "Couldn't read the file", message: error.localizedDescription)
        }
    }

    private func describe(_ r: CSVImport.Result) -> String {
        var lines = ["Filled in \(r.daysAdded) habit days."]
        if r.daysSkipped > 0 { lines.append("Left \(r.daysSkipped) days that already had something logged.") }
        if !r.habitsAdded.isEmpty { lines.append("Added \(r.habitsAdded.joined(separator: ", ")).") }
        if !r.habitsLeftOut.isEmpty {
            lines.append("Left out \(r.habitsLeftOut.joined(separator: ", ")): the free version has room for 3 habits of your own.")
        }
        return lines.joined(separator: " ")
    }
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
