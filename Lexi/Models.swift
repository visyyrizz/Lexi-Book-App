import Foundation
import SwiftData

@Model
final class BookList {
    var id: UUID = UUID()
    var name: String = ""
    var createdAt: Date = Date()
    var author: String = ""
    /// Cover image (JPEG), stored outside the database file so the store stays small.
    @Attribute(.externalStorage) var coverData: Data?
    /// Set once an automatic cover search has run, so it isn't repeated on every launch.
    var coverChecked: Bool = false
    @Relationship(deleteRule: .cascade, inverse: \SavedWord.list)
    var words: [SavedWord] = []

    init(name: String) {
        self.name = name
    }
}

@Model
final class SavedWord {
    var word: String = ""
    var partOfSpeech: String = ""
    var definition: String = ""
    var phonetic: String = ""
    var audioURL: String = ""
    var contextualMeaning: String = ""
    var originalSentence: String = ""
    var exampleSentence: String = ""
    var savedAt: Date = Date()
    var list: BookList?

    // Spaced repetition state (see SRS). New words are due immediately.
    var srsEase: Double = 2.5
    var srsInterval: Double = 0
    var srsReps: Int = 0
    var srsLapses: Int = 0
    var dueDate: Date = Date()
    var lastReviewed: Date?
    var quizCorrect: Int = 0
    var quizWrong: Int = 0

    init(word: String, partOfSpeech: String, definition: String, phonetic: String,
         audioURL: String, contextualMeaning: String, originalSentence: String,
         exampleSentence: String) {
        self.word = word
        self.partOfSpeech = partOfSpeech
        self.definition = definition
        self.phonetic = phonetic
        self.audioURL = audioURL
        self.contextualMeaning = contextualMeaning
        self.originalSentence = originalSentence
        self.exampleSentence = exampleSentence
    }
}

/// One flashcard rating or quiz answer. Stores the word text so history survives deleting the word.
@Model
final class ReviewLog {
    var date: Date = Date()
    var word: String = ""
    /// "flashcard" or "quiz"
    var source: String = ""
    var correct: Bool = false

    init(word: String, source: String, correct: Bool) {
        self.word = word
        self.source = source
        self.correct = correct
    }
}

@Model
final class QuizResult {
    var date: Date = Date()
    var correct: Int = 0
    var total: Int = 0
    var scope: String = ""

    init(correct: Int, total: Int, scope: String) {
        self.correct = correct
        self.total = total
        self.scope = scope
    }
}

extension SavedWord {
    /// Words match when they're equal ignoring case, accents and surrounding punctuation.
    static func key(_ word: String) -> String {
        word.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.symbols).union(.whitespacesAndNewlines))
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    /// How much revision history a copy has, used to pick which duplicate to keep.
    fileprivate var progressScore: Int { srsReps * 100 + quizCorrect + quizWrong + srsLapses }
}

extension BookList {
    func savedWord(matching word: String) -> SavedWord? {
        let key = SavedWord.key(word)
        return words.first { SavedWord.key($0.word) == key }
    }

    /// Groups of copies of the same word in this book. In each group the first item is the
    /// one to keep (most revision progress, then the earliest saved); the rest are extras.
    var duplicateGroups: [[SavedWord]] {
        Dictionary(grouping: words, by: { SavedWord.key($0.word) })
            .values
            .filter { $0.count > 1 }
            .map { $0.sorted { ($0.progressScore, $1.savedAt) > ($1.progressScore, $0.savedAt) } }
    }

    var duplicateCount: Int { duplicateGroups.reduce(0) { $0 + $1.count - 1 } }
}
