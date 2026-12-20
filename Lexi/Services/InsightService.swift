import Foundation
import FoundationModels

@Generable
struct WordInsight {
    @Guide(description: "One or two plain sentences explaining what the word means in the given book sentence, based on its context.")
    var contextualMeaning: String
    @Guide(description: "A new, natural everyday sentence using the word in the same sense. Must differ from the book sentence.")
    var exampleSentence: String
    @Guide(description: "A short, simple definition of the word in the sense used in the book sentence.")
    var simpleDefinition: String
}

enum InsightService {
    enum InsightError: LocalizedError {
        case unavailable(String)
        var errorDescription: String? {
            if case .unavailable(let m) = self { return m }
            return nil
        }
    }

    static func generate(word: String, sentence: String, senses: [String]) async throws -> WordInsight {
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            break
        case .unavailable(let reason):
            switch reason {
            case .appleIntelligenceNotEnabled:
                throw InsightError.unavailable("Turn on Apple Intelligence in Settings to get contextual meanings.")
            case .modelNotReady:
                throw InsightError.unavailable("The on-device model is still downloading. Try again soon.")
            default:
                throw InsightError.unavailable("The on-device model isn't available on this device.")
            }
        }

        let session = LanguageModelSession(instructions: """
            You help a reader understand unfamiliar words in physical books. \
            Be concise and use simple language. Pick the sense of the word that fits the sentence.
            """)
        let senseText = senses.isEmpty ? "(none available)" : senses.map { "- \($0)" }.joined(separator: "\n")
        let prompt = """
            Word: \(word)
            Sentence from the book: \(sentence.isEmpty ? "(none given; use the most common sense of the word)" : sentence)
            Dictionary senses:
            \(senseText)
            """
        let response = try await session.respond(to: prompt, generating: WordInsight.self)
        return response.content
    }
}
