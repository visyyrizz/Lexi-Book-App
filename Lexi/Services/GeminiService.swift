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
    /// Free limits per day in comments.
    static let allModels: [Model] = [
        Model(id: "gemini-helium", name: "Gemini Helium", fastThinking: "minimal"),               // 20
        Model(id: "gemini-4-hydrogen", name: "Gemini 4 Hydrogen", fastThinking: "low"),           // 20
        Model(id: "gemini-3.8-flash", name: "Gemini 3.8 Flash", fastThinking: "low"),             // 20
        Model(id: "gemini-3.6-flash", name: "Gemini 3.6 Flash", fastThinking: "minimal"),         // 20
        Model(id: "gemini-3-flash-preview", name: "Gemini 3 Flash", fastThinking: "minimal"),     // 20
        Model(id: "gemini-3.5-flash-lite", name: "Gemini 3.5 Flash-Lite", fastThinking: "minimal"), // 500
        Model(id: "gemini-3.1-flash-lite", name: "Gemini 3.1 Flash-Lite", fastThinking: "minimal"), // 500
    ]
    private static let flashLite = allModels.filter { $0.id.contains("flash-lite") }

    static let preferSpeedKey = "ai.preferSpeed"
    /// On by default: Flash-Lite models answer fastest and have the largest free quota.
    static var preferSpeed: Bool { UserDefaults.standard.object(forKey: preferSpeedKey) as? Bool ?? true }

    /// Order in which lookups try models.
    static var lookupModels: [Model] {
        preferSpeed ? flashLite + allModels.filter { !$0.id.contains("flash-lite") } : allModels
    }
    /// Chat and key checks always use the fast, high-quota models.
    static var chatModels: [Model] { flashLite }

    static func displayName(_ id: String) -> String {
        allModels.first { $0.id == id }?.name ?? id
    }

    struct GeminiError: LocalizedError {
        let message: String
        var isInvalidKey = false
        var isRateLimited = false
        var isDailyLimit = false
        /// The model doesn't exist (anymore) for this key, e.g. a retired preview.
        var isModelUnavailable = false
        /// Gemini answered with a 5xx error (overloaded or down).
        var isServerError = false
        var isTooSlow = false
        var errorDescription: String? { message }
    }

    private static let endpoint = URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions")!

    /// Streams the model's text output. `onText` receives the full text so far.
    /// `timeout` is how long to wait without any data before giving up on the model.
    /// Returns the interaction ID, which a follow-up turn can pass as `previousID`.
    @discardableResult
    static func stream(apiKey: String, model: String, input: String, system: String? = nil, previousID: String? = nil,
                       store: Bool = false, thinking: String = "minimal", schema: [String: Any]? = nil,
                       timeout: TimeInterval = 8, endpoint: URL = endpoint,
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

        var request = URLRequest(url: endpoint, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("2026-05-20", forHTTPHeaderField: "Api-Revision")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        var text = ""
        var interactionID: String?
        do {
            (bytes, response) = try await URLSession.shared.bytes(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status != 200 {
                var data = Data()
                for try await byte in bytes { data.append(byte) }
                throw error(from: data, status: status)
            }

            // Server-sent events: each "data:" line is a JSON event. Text arrives in
            // "model_output" steps; thinking steps are skipped.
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
        } catch let urlError as URLError where urlError.code == .timedOut {
            throw GeminiError(message: "Gemini was too slow to respond.", isTooSlow: true)
        }
        if text.isEmpty { throw GeminiError(message: "Gemini didn't return an answer. Try again.", isServerError: true) }
        return interactionID
    }

    /// Tries models in order. Models that hit their limit, are slow, or are down are skipped,
    /// and remembered for a while so later requests don't wait on them again.
    /// At most `maxAttempts` slow or failing models are tried before giving up.
    static func streamWithFallback(apiKey: String, models: [Model], input: String, system: String? = nil,
                                   previousID: String? = nil, store: Bool = false, thinking: String? = nil,
                                   schema: [String: Any]? = nil, timeout: TimeInterval = 8, maxAttempts: Int = 2,
                                   endpoint: URL = endpoint,
                                   onText: (String) -> Void) async throws -> (id: String?, model: String) {
        var lastError: Error = GeminiError(message: "Gemini's free limit is used up for today.",
                                           isRateLimited: true, isDailyLimit: true)
        var attempts = 0
        for model in models where !Quota.isSkipped(model.id) {
            if attempts >= maxAttempts { break }
            do {
                let id = try await stream(apiKey: apiKey, model: model.id, input: input, system: system,
                                          previousID: previousID, store: store,
                                          thinking: thinking ?? model.fastThinking,
                                          schema: schema, timeout: timeout, endpoint: endpoint, onText: onText)
                return (id, model.id)
            } catch let error as GeminiError {
                lastError = error
                if error.isRateLimited {
                    Quota.skip(model.id, error.isDailyLimit ? .daily : .minute)  // answered fast: not an attempt
                } else if error.isModelUnavailable {
                    Quota.skip(model.id, .gone)
                } else if error.isTooSlow {
                    Quota.skip(model.id, .slow); attempts += 1
                } else if error.isServerError {
                    Quota.skip(model.id, .down); attempts += 1
                } else {
                    throw error  // bad key etc: other models won't help
                }
            }
        }
        throw lastError
    }

    /// Checks a key with a tiny request.
    static func test(apiKey: String) async throws {
        try await streamWithFallback(apiKey: apiKey, models: chatModels, input: "Reply with the single word OK.",
                                     timeout: 15) { _ in }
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
            let daily = ["per day", "PerDay", "daily"].contains { message.localizedCaseInsensitiveContains($0) }
            return GeminiError(message: daily ? "Gemini's free limit is used up for today." : "Too many Gemini requests in a minute.",
                               isRateLimited: true, isDailyLimit: daily)
        }
        if status >= 500 {
            return GeminiError(message: "Gemini is having problems right now.", isServerError: true)
        }
        return GeminiError(message: message)
    }

    /// Remembers which models to skip for a while, and why.
    enum Quota {
        enum Reason: String {
            case daily, minute, slow, down, gone

            var phrase: String {
                switch self {
                case .daily: "reached its free daily limit"
                case .minute: "hit its per-minute limit"
                case .slow: "was too slow"
                case .down: "is having problems"
                case .gone: "isn't available"
                }
            }
        }

        private static func untilKey(_ model: String) -> String { "gemini.skipUntil.\(model)" }
        private static func reasonKey(_ model: String) -> String { "gemini.skipReason.\(model)" }

        /// Daily free quotas reset at midnight Pacific time.
        static var nextReset: Date {
            var pacific = Calendar(identifier: .gregorian)
            pacific.timeZone = TimeZone(identifier: "America/Los_Angeles")!
            return pacific.nextDate(after: .now, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime) ?? .now
        }

        static func skip(_ model: String, _ reason: Reason) {
            let until: Date
            switch reason {
            case .daily, .gone: until = nextReset
            case .minute: until = .now.addingTimeInterval(60)
            case .slow: until = .now.addingTimeInterval(10 * 60)
            case .down: until = .now.addingTimeInterval(5 * 60)
            }
            UserDefaults.standard.set(until, forKey: untilKey(model))
            UserDefaults.standard.set(reason.rawValue, forKey: reasonKey(model))
        }

        static func isSkipped(_ model: String) -> Bool {
            guard let until = UserDefaults.standard.object(forKey: untilKey(model)) as? Date else { return false }
            return until > .now
        }

        static func reason(_ model: String) -> Reason? {
            guard isSkipped(model), let raw = UserDefaults.standard.string(forKey: reasonKey(model)) else { return nil }
            return Reason(rawValue: raw)
        }

        static func reset(_ model: String) {
            UserDefaults.standard.removeObject(forKey: untilKey(model))
            UserDefaults.standard.removeObject(forKey: reasonKey(model))
        }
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
