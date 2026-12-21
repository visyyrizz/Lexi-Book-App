import Foundation
import FoundationModels

/// Fields are generated in this order, so the definition streams in first.
@Generable
struct WordInsight {
    @Guide(description: "A clear, simple definition of the word in the sense used in the sentence, in one or two short sentences. Don't use the word itself.")
    var definition: String
    @Guide(description: "One or two plain sentences explaining what the word means in the given book sentence.")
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

enum InsightSource {
    case gemini(model: String)
    case onDevice

    var label: String {
        switch self {
        case .gemini(let model): "Explained by \(GeminiService.displayName(model))"
        case .onDevice: "Explained by on-device AI"
        }
    }
}

struct InsightResult {
    var source: InsightSource
    /// Why Gemini wasn't used, when a key is set but the request failed.
    var note: String?
    /// Set when this lookup used a different model than the previous one.
    var switchNotice: String?
}

/// Remembers which model answered the last lookup, and describes changes.
enum ModelTracker {
    static let onDevice = "on-device"
    private static let key = "ai.lastLookupModel"

    static var current: String? { UserDefaults.standard.string(forKey: key) }

    static func displayName(_ id: String) -> String {
        id == onDevice ? "On-device AI" : GeminiService.displayName(id)
    }

    /// Records the model used and returns a message if it changed.
    static func record(_ id: String, onDeviceReason: String? = nil) -> String? {
        let previous = current
        UserDefaults.standard.set(id, forKey: key)
        guard let previous, previous != id else { return nil }
        let name = displayName(id)
        if id == onDevice {
            return "Switched to on-device AI. \(onDeviceReason ?? "")".trimmingCharacters(in: .whitespaces)
        }
        if previous == onDevice { return "Switched back to \(name)." }
        let order = GeminiService.lookupModels.map(\.id)
        let wentDown = (order.firstIndex(of: id) ?? 0) > (order.firstIndex(of: previous) ?? 0)
        return wentDown
            ? "Switched to \(name). \(displayName(previous)) reached its free daily limit."
            : "Switched back to \(name). Free limits have reset."
    }

    static var resetTime: String {
        GeminiService.Quota.nextReset.formatted(date: .omitted, time: .shortened)
    }
}

/// Writes the definition, contextual meaning and example. Uses Gemini when an API key
/// is saved, otherwise (or if Gemini fails) Apple's on-device model.
enum InsightService {
    struct InsightError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static let guidance = """
        You help a reader understand unfamiliar English words they meet in books. \
        Explain like a friendly, knowledgeable teacher: clear everyday words, no jargon, no circular definitions. \
        Choose the sense that fits the reader's sentence, including modern or specialised senses \
        (for example legal, medical, academic or business meanings). \
        The dictionary senses are only hints: they may be incomplete or outdated, so rely on your own knowledge when they don't fit.
        """

    static func prompt(word: String, sentence: String, senses: [String]) -> String {
        let senseText = senses.isEmpty ? "(none available)" : senses.map { "- \($0)" }.joined(separator: "\n")
        return """
            Word: \(word)
            Sentence from the book: \(sentence.isEmpty ? "(none given; explain the most common meaning)" : sentence)
            Dictionary senses (hints):
            \(senseText)
            """
    }

    @MainActor
    static func stream(word: String, sentence: String, senses: [String],
                       onUpdate: (InsightDraft) -> Void) async throws -> InsightResult {
        var note: String?
        var notice: String?
        if let key = GeminiKey.current {
            do {
                let model = try await streamGemini(key: key, word: word, sentence: sentence, senses: senses, onUpdate: onUpdate)
                return InsightResult(source: .gemini(model: model), switchNotice: ModelTracker.record(model))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                let gemini = error as? GeminiService.GeminiError
                let reason = gemini?.isInvalidKey == true ? "Your Gemini key isn't valid."
                    : gemini?.isDailyLimit == true ? "Gemini's free limits are used up until \(ModelTracker.resetTime)."
                    : gemini?.isRateLimited == true ? "Too many Gemini requests this minute."
                    : "Couldn't reach Gemini."
                note = "\(reason) On-device AI was used."
                notice = ModelTracker.record(ModelTracker.onDevice, onDeviceReason: reason)
                onUpdate(InsightDraft())
            }
        }
        try await streamOnDevice(word: word, sentence: sentence, senses: senses, onUpdate: onUpdate)
        return InsightResult(source: .onDevice, note: notice == nil ? note : nil, switchNotice: notice)
    }

    // MARK: Gemini

    private static let schema: [String: Any] = [
        "type": "object",
        "properties": [
            "definition": ["type": "string", "description":
                "A clear definition of the word in the sense used in the sentence, in one or two short sentences (max 35 words) that a teenager would understand. Don't use the word itself."],
            "contextual_meaning": ["type": "string", "description":
                "One or two sentences explaining what the word means in this exact book sentence. If no sentence was given, briefly say when people typically use the word."],
            "example_sentence": ["type": "string", "description":
                "A new, natural everyday sentence using the word in the same sense, different from the book sentence."],
        ],
        "required": ["definition", "contextual_meaning", "example_sentence"],
    ]

    @MainActor
    private static func streamGemini(key: String, word: String, sentence: String, senses: [String],
                                     onUpdate: (InsightDraft) -> Void) async throws -> String {
        try await GeminiService.streamWithFallback(
            apiKey: key, models: GeminiService.lookupModels,
            input: prompt(word: word, sentence: sentence, senses: senses),
            system: guidance, schema: schema) { json in
            onUpdate(InsightDraft(definition: PartialJSON.string("definition", in: json),
                                  contextualMeaning: PartialJSON.string("contextual_meaning", in: json),
                                  exampleSentence: PartialJSON.string("example_sentence", in: json)))
        }.model
    }

    // MARK: On-device

    @MainActor
    private static func streamOnDevice(word: String, sentence: String, senses: [String],
                                       onUpdate: (InsightDraft) -> Void) async throws {
        switch SystemLanguageModel.default.availability {
        case .available:
            break
        case .unavailable(let reason):
            switch reason {
            case .appleIntelligenceNotEnabled:
                throw InsightError(message: "Turn on Apple Intelligence, or add a Gemini key in AI Settings, for clearer explanations.")
            case .modelNotReady:
                throw InsightError(message: "The on-device model is still downloading. Try again soon.")
            default:
                throw InsightError(message: "On-device AI isn't available. Add a Gemini key in AI Settings.")
            }
        }
        let session = LanguageModelSession(instructions: guidance)
        do {
            for try await snapshot in session.streamResponse(to: prompt(word: word, sentence: sentence, senses: senses),
                                                             generating: WordInsight.self) {
                let partial = snapshot.content
                onUpdate(InsightDraft(definition: partial.definition,
                                      contextualMeaning: partial.contextualMeaning,
                                      exampleSentence: partial.exampleSentence))
            }
        } catch is LanguageModelSession.GenerationError {
            // Includes the on-device safety filter refusing harmless words.
            throw InsightError(message: "The on-device AI couldn't explain this word. Showing the dictionary definition.")
        }
    }
}
