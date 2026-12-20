import Foundation
import FoundationModels

/// Fields are generated in this order, so the definition streams in first.
@Generable
struct WordInsight {
    @Guide(description: """
        A clear, learner-friendly definition of the word in the sense used in the sentence, \
        in one plain sentence of at most 25 words. Explain the general meaning, not this sentence. \
        Do not use the word itself or its forms.
        """)
    var definition: String
    @Guide(description: "One or two plain sentences explaining what the word means in the given book sentence, based on its context.")
    var contextualMeaning: String
    @Guide(description: "A new, natural everyday sentence using the word in the same sense. Must differ from the book sentence.")
    var exampleSentence: String
}

/// What has been generated so far while the response streams in.
struct InsightDraft {
    var definition: String?
    var contextualMeaning: String?
    var exampleSentence: String?
}

enum InsightService {
    enum InsightError: LocalizedError {
        case unavailable(String)
        var errorDescription: String? {
            if case .unavailable(let m) = self { return m }
            return nil
        }
    }

    /// Streams the insight, calling `onUpdate` as each field fills in.
    @MainActor
    static func stream(word: String, sentence: String, senses: [String],
                       onUpdate: (InsightDraft) -> Void) async throws {
        switch SystemLanguageModel.default.availability {
        case .available:
            break
        case .unavailable(let reason):
            switch reason {
            case .appleIntelligenceNotEnabled:
                throw InsightError.unavailable("Turn on Apple Intelligence in Settings to get clear definitions and contextual meanings.")
            case .modelNotReady:
                throw InsightError.unavailable("The on-device model is still downloading. Try again soon.")
            default:
                throw InsightError.unavailable("The on-device model isn't available on this device.")
            }
        }

        let session = LanguageModelSession(instructions: """
            You help a reader understand unfamiliar words in physical books. \
            Write like a good learner's dictionary: simple everyday words, short and precise. \
            Pick the sense of the word that fits the sentence. \
            When dictionary senses are given, treat them as the facts and don't invent other meanings.
            """)
        let senseText = senses.isEmpty ? "(none available)" : senses.map { "- \($0)" }.joined(separator: "\n")
        let prompt = """
            Word: \(word)
            Sentence from the book: \(sentence.isEmpty ? "(none given; use the most common sense of the word)" : sentence)
            Dictionary senses:
            \(senseText)
            """
        for try await snapshot in session.streamResponse(to: prompt, generating: WordInsight.self) {
            let partial = snapshot.content
            onUpdate(InsightDraft(definition: partial.definition,
                                  contextualMeaning: partial.contextualMeaning,
                                  exampleSentence: partial.exampleSentence))
        }
    }
}
