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
