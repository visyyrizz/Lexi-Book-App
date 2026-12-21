import Foundation

/// Calls Google's Gemini API (Interactions endpoint) with streaming responses.
enum GeminiService {
    struct Model {
        let id: String
        let name: String
        /// Fastest thinking level the model accepts (Hydrogen and 3.8 Flash don't support "minimal").
        let fastThinking: String
    }

    /// Free-tier text models from best to lowest quality (per Google's upgrade guide).
    /// When one model's free quota runs out, the next is used. Free limits per day in comments.
    static let lookupModels: [Model] = [
        Model(id: "gemini-helium", name: "Gemini Helium", fastThinking: "minimal"),               // 20
        Model(id: "gemini-4-hydrogen", name: "Gemini 4 Hydrogen", fastThinking: "low"),           // 20
        Model(id: "gemini-3.8-flash", name: "Gemini 3.8 Flash", fastThinking: "low"),             // 20
        Model(id: "gemini-3.6-flash", name: "Gemini 3.6 Flash", fastThinking: "minimal"),         // 20
        Model(id: "gemini-3-flash-preview", name: "Gemini 3 Flash", fastThinking: "minimal"),     // 20
        Model(id: "gemini-3.5-flash-lite", name: "Gemini 3.5 Flash-Lite", fastThinking: "minimal"), // 500
        Model(id: "gemini-3.1-flash-lite", name: "Gemini 3.1 Flash-Lite", fastThinking: "minimal"), // 500
    ]
    /// Chat and key checks use the high-quota models so lookups keep the best models' quota.
    static let chatModels: [Model] = Array(lookupModels.suffix(2))

    static func displayName(_ id: String) -> String {
        lookupModels.first { $0.id == id }?.name ?? id
    }
    private static let endpoint = URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions")!

    struct GeminiError: LocalizedError {
        let message: String
        var isInvalidKey = false
        var isRateLimited = false
        var isDailyLimit = false
        /// The model doesn't exist (anymore) for this key, e.g. a retired preview.
        var isModelUnavailable = false
        var errorDescription: String? { message }
    }

    /// Streams the model's text output. `onText` receives the full text so far.
    /// Returns the interaction ID, which a follow-up turn can pass as `previousID`.
    @discardableResult
    static func stream(apiKey: String, model: String, input: String, system: String? = nil, previousID: String? = nil,
                       store: Bool = false, thinking: String = "minimal", schema: [String: Any]? = nil,
                       onText: (String) -> Void) async throws -> String? {
        var body: [String: Any] = [
            "model": model,
            "input": input,
            "stream": true,
            "store": store,
            "generation_config": ["thinking_level": thinking],
        ]
        if let system { body["system_instruction"] = system }
        if let previousID { body["previous_interaction_id"] = previousID }
        if let schema {
            body["response_format"] = ["type": "text", "mime_type": "application/json", "schema": schema]
        }

        var request = URLRequest(url: endpoint, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("2026-05-20", forHTTPHeaderField: "Api-Revision")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status != 200 {
            var data = Data()
            for try await byte in bytes { data.append(byte) }
            throw error(from: data, status: status)
        }

        // Server-sent events: each "data:" line is a JSON event. Text arrives in
        // "model_output" steps; thinking steps are skipped.
        var text = ""
        var interactionID: String?
        var outputSteps = Set<Int>()
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { break }
            guard let data = payload.data(using: .utf8),
                  let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            if let failure = event["error"] as? [String: Any] {
                throw GeminiError(message: failure["message"] as? String ?? "Gemini returned an error.")
            }
            if let interaction = event["interaction"] as? [String: Any], let id = interaction["id"] as? String {
                interactionID = id
            }
            let index = event["index"] as? Int ?? -1
            switch event["event_type"] as? String {
            case "step.start":
                guard let step = event["step"] as? [String: Any], step["type"] as? String == "model_output" else { break }
                outputSteps.insert(index)
                for part in step["content"] as? [[String: Any]] ?? [] where part["type"] as? String == "text" {
                    text += part["text"] as? String ?? ""
                }
                onText(text)
            case "step.delta":
                guard outputSteps.contains(index), let delta = event["delta"] as? [String: Any],
                      delta["type"] as? String == "text", let piece = delta["text"] as? String else { break }
                text += piece
                onText(text)
            default:
                break
            }
        }
        if text.isEmpty { throw GeminiError(message: "Gemini didn't return an answer. Try again.") }
        return interactionID
    }

    /// Tries each model in order, skipping ones whose free quota is used up.
    /// Returns the interaction ID and the model that answered.
    /// `thinking` nil means each model's fastest level.
    static func streamWithFallback(apiKey: String, models: [Model], input: String, system: String? = nil,
                                   previousID: String? = nil, store: Bool = false, thinking: String? = nil,
                                   schema: [String: Any]? = nil,
                                   onText: (String) -> Void) async throws -> (id: String?, model: String) {
        var lastError: Error = GeminiError(message: "Gemini's free limit is used up for today.",
                                           isRateLimited: true, isDailyLimit: true)
        for model in models where !Quota.isExhausted(model.id) {
            do {
                let id = try await stream(apiKey: apiKey, model: model.id, input: input, system: system,
                                          previousID: previousID, store: store,
                                          thinking: thinking ?? model.fastThinking,
                                          schema: schema, onText: onText)
                return (id, model.id)
            } catch let error as GeminiError where error.isRateLimited || error.isModelUnavailable {
                Quota.markExhausted(model.id, daily: error.isDailyLimit || error.isModelUnavailable)
                lastError = error
            }
        }
        throw lastError
    }

    /// Checks a key with a tiny request.
    static func test(apiKey: String) async throws {
        try await streamWithFallback(apiKey: apiKey, models: chatModels, input: "Reply with the single word OK.") { _ in }
    }

    /// Remembers which models hit their free limit, so Lexi doesn't keep asking them.
    enum Quota {
        private static func key(_ model: String) -> String { "gemini.exhaustedUntil.\(model)" }

        static func isExhausted(_ model: String) -> Bool {
            guard let until = UserDefaults.standard.object(forKey: key(model)) as? Date else { return false }
            return until > .now
        }

        /// Daily free quotas reset at midnight Pacific time.
        static var nextReset: Date {
            var pacific = Calendar(identifier: .gregorian)
            pacific.timeZone = TimeZone(identifier: "America/Los_Angeles")!
            return pacific.nextDate(after: .now, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime) ?? .now
        }

        static func markExhausted(_ model: String, daily: Bool) {
            let until = daily ? nextReset : Date.now.addingTimeInterval(60)
            UserDefaults.standard.set(until, forKey: key(model))
        }
    }

    private static func error(from data: Data, status: Int) -> GeminiError {
        let json = try? JSONSerialization.jsonObject(with: data)
        let object = (json as? [[String: Any]])?.first ?? json as? [String: Any]
        let error = object?["error"] as? [String: Any]
        let message = error?["message"] as? String ?? "Gemini request failed (HTTP \(status))."
        let invalidKey = message.localizedCaseInsensitiveContains("API key")
            && (status == 400 || status == 401 || status == 403)
        if invalidKey {
            return GeminiError(message: "Your Gemini API key isn't valid. Check it in AI Settings.", isInvalidKey: true)
        }
        if status == 404 || message.localizedCaseInsensitiveContains("not found")
            || message.localizedCaseInsensitiveContains("is not supported") {
            return GeminiError(message: message, isModelUnavailable: true)
        }
        if status == 429 {
            let daily = message.localizedCaseInsensitiveContains("per day") || message.localizedCaseInsensitiveContains("PerDay")
            return GeminiError(message: daily ? "Gemini's free limit is used up for today." : "Too many Gemini requests in a minute.",
                               isRateLimited: true, isDailyLimit: daily)
        }
        return GeminiError(message: message)
    }
}

enum PartialJSON {
    /// Reads a string field from JSON that may still be streaming in (unterminated).
    static func string(_ key: String, in json: String) -> String? {
        guard let keyRange = json.range(of: "\"\(key)\"") else { return nil }
        var i = keyRange.upperBound
        while i < json.endIndex, json[i] == ":" || json[i].isWhitespace { i = json.index(after: i) }
        guard i < json.endIndex, json[i] == "\"" else { return nil }
        i = json.index(after: i)
        var raw = ""
        var escaped = false
        while i < json.endIndex {
            let c = json[i]
            if escaped {
                raw.append("\\"); raw.append(c); escaped = false
            } else if c == "\\" {
                escaped = true
            } else if c == "\"" {
                break
            } else {
                raw.append(c)
            }
            i = json.index(after: i)
        }
        if let data = "\"\(raw)\"".data(using: .utf8), let decoded = try? JSONDecoder().decode(String.self, from: data) {
            return decoded
        }
        return raw.replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\\"", with: "\"")
    }
}
