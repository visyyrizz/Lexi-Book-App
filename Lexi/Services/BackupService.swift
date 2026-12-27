import Foundation
import SwiftData

/// Everything Lexi stores, in a form that can be written to a file and read back.
struct LexiBackup: Codable {
    static let currentVersion = 1

    var version = LexiBackup.currentVersion
    var createdAt = Date()
    var books: [Book]
    var reviewLogs: [Log]
    var quizResults: [Quiz]

    struct Book: Codable {
        var id: UUID
        var name: String
        var author: String
        var createdAt: Date
        var coverData: Data?
        var coverChecked: Bool
        var words: [Word]
    }

    struct Word: Codable {
        var word, partOfSpeech, definition, phonetic, audioURL: String
        var contextualMeaning, originalSentence, exampleSentence: String
        var savedAt: Date
        var srsEase, srsInterval: Double
        var srsReps, srsLapses: Int
        var dueDate: Date
        var lastReviewed: Date?
        var quizCorrect, quizWrong: Int
    }

    struct Log: Codable {
        var date: Date
        var word: String
        var source: String
        var correct: Bool
    }

    struct Quiz: Codable {
        var date: Date
        var correct: Int
        var total: Int
        var scope: String
    }

    var wordCount: Int { books.reduce(0) { $0 + $1.words.count } }
}

extension LexiBackup.Word {
    init(_ w: SavedWord) {
        self.init(word: w.word, partOfSpeech: w.partOfSpeech, definition: w.definition, phonetic: w.phonetic,
                  audioURL: w.audioURL, contextualMeaning: w.contextualMeaning, originalSentence: w.originalSentence,
                  exampleSentence: w.exampleSentence, savedAt: w.savedAt, srsEase: w.srsEase,
                  srsInterval: w.srsInterval, srsReps: w.srsReps, srsLapses: w.srsLapses, dueDate: w.dueDate,
                  lastReviewed: w.lastReviewed, quizCorrect: w.quizCorrect, quizWrong: w.quizWrong)
    }

    func makeSavedWord() -> SavedWord {
        let s = SavedWord(word: word, partOfSpeech: partOfSpeech, definition: definition, phonetic: phonetic,
                          audioURL: audioURL, contextualMeaning: contextualMeaning,
                          originalSentence: originalSentence, exampleSentence: exampleSentence)
        s.savedAt = savedAt
        applyProgress(to: s)
        return s
    }

    func applyProgress(to s: SavedWord) {
        s.srsEase = srsEase
        s.srsInterval = srsInterval
        s.srsReps = srsReps
        s.srsLapses = srsLapses
        s.dueDate = dueDate
        s.lastReviewed = lastReviewed
        s.quizCorrect = quizCorrect
        s.quizWrong = quizWrong
    }
}

struct BackupError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

@MainActor
enum BackupService {
    struct RestoreSummary {
        var books = 0
        var words = 0
        var updatedWords = 0
        var history = 0

        var text: String {
            if books == 0 && words == 0 && updatedWords == 0 && history == 0 {
                return "Everything in this backup is already in Lexi."
            }
            var parts: [String] = []
            if books > 0 { parts.append("\(books) \(books == 1 ? "book" : "books")") }
            if words > 0 { parts.append("\(words) \(words == 1 ? "word" : "words")") }
            if updatedWords > 0 { parts.append("revision progress for \(updatedWords) \(updatedWords == 1 ? "word" : "words")") }
            if history > 0 && parts.isEmpty { parts.append("your revision history") }
            return "Restored " + parts.joined(separator: ", ") + "."
        }
    }

    static func make(_ context: ModelContext) throws -> LexiBackup {
        let lists = try context.fetch(FetchDescriptor<BookList>(sortBy: [SortDescriptor(\.createdAt)]))
        var books = lists.map { list in
            LexiBackup.Book(id: list.id, name: list.name, author: list.author, createdAt: list.createdAt,
                            coverData: list.coverData, coverChecked: list.coverChecked,
                            words: list.words.sorted { $0.savedAt < $1.savedAt }.map(LexiBackup.Word.init))
        }
        // Words that somehow lost their book are kept too.
        let orphans = try context.fetch(FetchDescriptor<SavedWord>()).filter { $0.list == nil }
        if !orphans.isEmpty {
            books.append(LexiBackup.Book(id: UUID(), name: "Unsorted words", author: "", createdAt: .now,
                                         coverData: nil, coverChecked: true, words: orphans.map(LexiBackup.Word.init)))
        }
        let logs = try context.fetch(FetchDescriptor<ReviewLog>()).map {
            LexiBackup.Log(date: $0.date, word: $0.word, source: $0.source, correct: $0.correct)
        }
        let quizzes = try context.fetch(FetchDescriptor<QuizResult>()).map {
            LexiBackup.Quiz(date: $0.date, correct: $0.correct, total: $0.total, scope: $0.scope)
        }
        return LexiBackup(books: books, reviewLogs: logs, quizResults: quizzes)
    }

    nonisolated static func encode(_ backup: LexiBackup) throws -> Data {
        try JSONEncoder().encode(backup)
    }

    nonisolated static func decode(_ data: Data) throws -> LexiBackup {
        let backup: LexiBackup
        do {
            backup = try JSONDecoder().decode(LexiBackup.self, from: data)
        } catch {
            throw BackupError(message: "This file isn't a Lexi backup, or it's damaged.")
        }
        guard backup.version <= LexiBackup.currentVersion else {
            throw BackupError(message: "This backup was made by a newer version of Lexi. Update Lexi first.")
        }
        return backup
    }

    /// Adds what's in the backup to Lexi. Nothing already in Lexi is deleted, and words
    /// already in a book aren't added twice (their progress is updated if the backup's is further along).
    static func restore(_ backup: LexiBackup, into context: ModelContext) throws -> RestoreSummary {
        var summary = RestoreSummary()
        var books = try context.fetch(FetchDescriptor<BookList>())

        for b in backup.books {
            let book: BookList
            if let found = books.first(where: { $0.id == b.id })
                ?? books.first(where: { $0.name.caseInsensitiveCompare(b.name) == .orderedSame }) {
                book = found
                if book.coverData == nil, let cover = b.coverData { book.coverData = cover }
                if book.author.isEmpty { book.author = b.author }
            } else {
                book = BookList(name: b.name)
                book.id = b.id
                book.author = b.author
                book.createdAt = b.createdAt
                book.coverData = b.coverData
                book.coverChecked = b.coverChecked
                context.insert(book)
                books.append(book)
                summary.books += 1
            }

            var existing = Dictionary(book.words.map { (SavedWord.key($0.word), $0) }, uniquingKeysWith: { a, _ in a })
            for w in b.words {
                let key = SavedWord.key(w.word)
                if let current = existing[key] {
                    if w.srsReps > current.srsReps
                        || (w.srsReps == current.srsReps && (w.lastReviewed ?? .distantPast) > (current.lastReviewed ?? .distantPast)) {
                        w.applyProgress(to: current)
                        summary.updatedWords += 1
                    }
                    continue
                }
                let saved = w.makeSavedWord()
                saved.list = book
                context.insert(saved)
                existing[key] = saved
                summary.words += 1
            }
        }

        var seenLogs = Set(try context.fetch(FetchDescriptor<ReviewLog>()).map { "\($0.date.timeIntervalSinceReferenceDate)|\($0.word)|\($0.source)" })
        for log in backup.reviewLogs where seenLogs.insert("\(log.date.timeIntervalSinceReferenceDate)|\(log.word)|\(log.source)").inserted {
            let entry = ReviewLog(word: log.word, source: log.source, correct: log.correct)
            entry.date = log.date
            context.insert(entry)
            summary.history += 1
        }

        var seenQuizzes = Set(try context.fetch(FetchDescriptor<QuizResult>()).map(\.date.timeIntervalSinceReferenceDate))
        for quiz in backup.quizResults where seenQuizzes.insert(quiz.date.timeIntervalSinceReferenceDate).inserted {
            let result = QuizResult(correct: quiz.correct, total: quiz.total, scope: quiz.scope)
            result.date = quiz.date
            context.insert(result)
            summary.history += 1
        }

        try context.save()
        return summary
    }

    /// Reads a backup file picked in Files (which may live in iCloud Drive).
    nonisolated static func read(_ url: URL) throws -> LexiBackup {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        var coordinatorError: NSError?
        var result: Result<Data, Error> = .failure(BackupError(message: "Couldn't open the file."))
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinatorError) { readURL in
            result = Result { try Data(contentsOf: readURL) }
        }
        if let coordinatorError { throw coordinatorError }
        return try decode(result.get())
    }
}

/// Daily backups to a folder the user picks in Files (ideally iCloud Drive), so they
/// survive the app being deleted. Keeps one file per day, the newest seven.
@MainActor
enum AutoBackup {
    static let bookmarkKey = "backup.folderBookmark"
    static let lastKey = "backup.lastAuto"
    static let filePrefix = "Lexi Backup "
    private static let keep = 7

    static var isConfigured: Bool { UserDefaults.standard.data(forKey: bookmarkKey) != nil }

    static var lastBackup: Date? {
        let t = UserDefaults.standard.double(forKey: lastKey)
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    static func setFolder(_ url: URL) throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let bookmark = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(bookmark, forKey: bookmarkKey)
        UserDefaults.standard.removeObject(forKey: lastKey)
    }

    static func turnOff() {
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        UserDefaults.standard.removeObject(forKey: lastKey)
    }

    static func folderURL() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale) else { return nil }
        if stale, url.startAccessingSecurityScopedResource() {
            if let fresh = try? url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil) {
                UserDefaults.standard.set(fresh, forKey: bookmarkKey)
            }
            url.stopAccessingSecurityScopedResource()
        }
        return url
    }

    static var folderName: String? { folderURL()?.lastPathComponent }

    /// Dates of the backups already in `folder` (also counts iCloud files not yet downloaded).
    nonisolated static func backupNames(in folder: URL) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names
            .map { $0.hasPrefix(".") && $0.hasSuffix(".icloud") ? String($0.dropFirst().dropLast(7)) : $0 }
            .filter { $0.hasPrefix(filePrefix) && $0.hasSuffix(".json") }
            .sorted(by: >)
    }

    /// Backups already present in the chosen folder, newest first.
    static func existingBackups() -> [String] {
        guard let folder = folderURL() else { return [] }
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        return backupNames(in: folder)
    }

    /// Backs up once a day when the app is opened.
    static func runIfDue(_ context: ModelContext) {
        guard isConfigured else { return }
        if let last = lastBackup, Date.now.timeIntervalSince(last) < 20 * 3600 { return }
        Task { try? await backUpNow(context) }
    }

    /// Writes today's backup. Skips writing when Lexi is empty, so an empty library
    /// (for example right after a reinstall) can never replace good backups.
    @discardableResult
    static func backUpNow(_ context: ModelContext) async throws -> Int {
        guard let folder = folderURL() else { throw BackupError(message: "Choose a backup folder first.") }
        let backup = try BackupService.make(context)
        guard backup.wordCount > 0 else { return 0 }
        UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: lastKey)
        let data = try BackupService.encode(backup)
        let name = filePrefix + Date.now.formatted(.iso8601.year().month().day()) + ".json"

        do {
            try await Task.detached(priority: .utility) {
                let access = folder.startAccessingSecurityScopedResource()
                defer { if access { folder.stopAccessingSecurityScopedResource() } }
                let file = folder.appendingPathComponent(name)
                var coordinatorError: NSError?
                var writeError: Error?
                NSFileCoordinator().coordinate(writingItemAt: file, options: .forReplacing, error: &coordinatorError) { url in
                    do { try data.write(to: url) } catch { writeError = error }
                }
                if let error = coordinatorError ?? writeError { throw error }

                // Keep only the newest few daily files.
                for old in backupNames(in: folder).dropFirst(keep) {
                    try? FileManager.default.removeItem(at: folder.appendingPathComponent(old))
                }
            }.value
        } catch {
            UserDefaults.standard.removeObject(forKey: lastKey)  // try again next launch
            throw BackupError(message: "Couldn't write the backup: \(error.localizedDescription)")
        }
        return backup.wordCount
    }
}
