import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// A backup file handed to the system "Save to Files" dialog.
struct BackupFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct BackupView: View {
    private enum ImportMode { case folder, file }

    @Environment(\.modelContext) private var context
    @Query private var words: [SavedWord]
    @AppStorage(AutoBackup.bookmarkKey) private var bookmark: Data?
    @AppStorage(AutoBackup.lastKey) private var lastBackup: Double = 0

    @State private var importMode: ImportMode = .file
    @State private var showImporter = false
    @State private var exportFile: BackupFile?
    @State private var pendingRestore: LexiBackup?
    @State private var isWorking = false
    @State private var status: (text: String, ok: Bool)?

    var body: some View {
        Form {
            Section {
                if bookmark != nil {
                    LabeledContent("Folder", value: AutoBackup.folderName ?? "Unavailable")
                    LabeledContent("Last backup", value: lastBackup > 0
                                   ? Date(timeIntervalSince1970: lastBackup).formatted(date: .abbreviated, time: .shortened)
                                   : "Not yet")
                    Button {
                        Task { await backUpNow() }
                    } label: {
                        HStack {
                            Text("Back Up Now")
                            if isWorking { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(isWorking || words.isEmpty)
                    Button("Change Folder") { pick(.folder) }
                    Button("Turn Off Automatic Backup", role: .destructive) { AutoBackup.turnOff(); bookmark = nil; lastBackup = 0 }
                } else {
                    Button {
                        pick(.folder)
                    } label: {
                        Label("Choose Backup Folder", systemImage: "folder.badge.plus")
                    }
                }
            } header: {
                Text("Automatic backup")
            } footer: {
                Text("Once a day, when you open Lexi, it saves a backup of all your books, words, covers and revision progress to this folder, keeping the last 7 days. Pick a folder in iCloud Drive so the backup survives even if Lexi or your iPhone is lost.")
            }

            Section {
                Button {
                    saveFile()
                } label: {
                    Label("Save a Backup File…", systemImage: "square.and.arrow.down")
                }
                .disabled(words.isEmpty)
                Button {
                    pick(.file)
                } label: {
                    Label("Restore from a Backup File…", systemImage: "arrow.counterclockwise")
                }
            } header: {
                Text("Manual")
            } footer: {
                Text("Restoring adds the books and words from a backup. Nothing already in Lexi is deleted, and words you already have aren't added twice. PDF exports can't be restored; use a backup file.")
            }

            if let status {
                Section {
                    Label(status.text, systemImage: status.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(status.ok ? .green : .red)
                }
            }
        }
        .navigationTitle("Backup & Restore")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: importMode == .folder ? [.folder] : [.json]) { result in
            handleImport(result)
        }
        .fileExporter(isPresented: Binding(get: { exportFile != nil }, set: { if !$0 { exportFile = nil } }),
                      document: exportFile, contentType: .json,
                      defaultFilename: AutoBackup.filePrefix + Date.now.formatted(.iso8601.year().month().day())) { result in
            if case .failure(let error) = result { status = (error.localizedDescription, false) }
            else { status = ("Backup file saved.", true) }
        }
        .confirmationDialog(restoreTitle, isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
                            titleVisibility: .visible, presenting: pendingRestore) { backup in
            Button("Restore") { restore(backup) }
        } message: { backup in
            Text("Backup from \(backup.createdAt.formatted(date: .abbreviated, time: .shortened)). Nothing already in Lexi will be deleted.")
        }
    }

    private var restoreTitle: String {
        guard let b = pendingRestore else { return "Restore?" }
        return "Restore \(b.wordCount) \(b.wordCount == 1 ? "word" : "words") from \(b.books.count) \(b.books.count == 1 ? "book" : "books")?"
    }

    private func pick(_ mode: ImportMode) {
        importMode = mode
        status = nil
        showImporter = true
    }

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            status = (error.localizedDescription, false)
        case .success(let url) where importMode == .folder:
            do {
                try AutoBackup.setFolder(url)
                bookmark = UserDefaults.standard.data(forKey: AutoBackup.bookmarkKey)
                lastBackup = 0
                let existing = AutoBackup.existingBackups()
                if words.isEmpty, let newest = existing.first {
                    status = ("This folder already has backups (newest: \(newest)). Tap Restore from a Backup File and pick it to get your words back.", true)
                } else {
                    Task { await backUpNow() }
                }
            } catch {
                status = ("Couldn't use that folder: \(error.localizedDescription)", false)
            }
        case .success(let url):
            do { pendingRestore = try BackupService.read(url) }
            catch { status = (error.localizedDescription, false) }
        }
    }

    private func backUpNow() async {
        isWorking = true
        defer { isWorking = false }
        do {
            let count = try await AutoBackup.backUpNow(context)
            lastBackup = AutoBackup.lastBackup?.timeIntervalSince1970 ?? 0
            status = count > 0 ? ("Backed up \(count) \(count == 1 ? "word" : "words").", true)
                               : ("Nothing to back up yet.", true)
        } catch {
            status = (error.localizedDescription, false)
        }
    }

    private func saveFile() {
        do { exportFile = BackupFile(data: try BackupService.encode(BackupService.make(context))) }
        catch { status = ("Couldn't create the backup: \(error.localizedDescription)", false) }
    }

    private func restore(_ backup: LexiBackup) {
        do { status = (try BackupService.restore(backup, into: context).text, true) }
        catch { status = ("Couldn't restore: \(error.localizedDescription)", false) }
    }
}
