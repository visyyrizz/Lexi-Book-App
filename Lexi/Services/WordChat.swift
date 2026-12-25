import Foundation
import FoundationModels

struct WordChatContext {
    var word: String
    var sentence: String
    var definition: String
    var contextualMeaning: String
}

/// A follow-up conversation about one word. Uses Gemini when a key is saved, otherwise on-device AI.
@MainActor
@Observable
final class WordChat {
    struct Message: Identifiable {
        let id = UUID()
        let fromUser: Bool
        var text: String
    }

    let context: WordChatContext
    let usesGemini: Bool
    private(set) var messages: [Message] = []
    private(set) var isResponding = false
    var errorText: String?

    private let geminiKey: String?
    private var previousID: String?
    private var session: LanguageModelSession?

    init(context: WordChatContext) {
        self.context = context
        geminiKey = GeminiKey.current
        usesGemini = geminiKey != nil
    }

    private var instructions: String {
        """
        You are a friendly English tutor helping a reader with the word "\(context.word)".
        \(context.sentence.isEmpty ? "" : "They found it in this sentence from a book: \"\(context.sentence)\"")
        Meaning: \(context.definition)
        \(context.contextualMeaning.isEmpty ? "" : "In that sentence: \(context.contextualMeaning)")
        Answer their follow-up questions in plain, simple language. Keep answers short (under 120 words) \
        unless they ask for more. Use short examples. Write plain text: no headings or tables; \
        use "- " for lists and **bold** sparingly.
        """
    }

    func send(_ text: String) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isResponding else { return }
        errorText = nil
        messages.append(Message(fromUser: true, text: question))
        messages.append(Message(fromUser: false, text: ""))
        let replyIndex = messages.count - 1
        isResponding = true

        Task {
            do {
                if let geminiKey {
                    previousID = try await GeminiService.streamWithFallback(
                        apiKey: geminiKey, models: GeminiService.chatModels, input: question, system: instructions,
                        previousID: previousID, store: true, thinking: "low", timeout: 20) { [weak self] text in
                            self?.messages[replyIndex].text = text
                        }.id
                } else {
                    try await askOnDevice(question, replyIndex: replyIndex)
                }
            } catch {
                if messages[replyIndex].text.isEmpty { messages.remove(at: replyIndex) }
                errorText = (error as? LanguageModelSession.GenerationError) != nil
                    ? "The on-device AI couldn't answer that. Try asking another way."
                    : error.localizedDescription
            }
            isResponding = false
        }
    }

    private func askOnDevice(_ question: String, replyIndex: Int) async throws {
        guard case .available = SystemLanguageModel.default.availability else {
            throw InsightService.InsightError(message: "On-device AI isn't available. Add a Gemini key in AI Settings.")
        }
        if session == nil { session = LanguageModelSession(instructions: instructions) }
        for try await snapshot in session!.streamResponse(to: question) {
            messages[replyIndex].text = snapshot.content
        }
    }
}
