import Foundation

/// Calls Google's Gemini API (Interactions endpoint) with streaming responses.
enum GeminiService {
    static let model = "gemini-helium"
    private static let endpoint = URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions")!

    struct GeminiError: LocalizedError {
        let message: String
        var isInvalidKey = false
        var isRateLimited = false
        var errorDescription: String? { message }
    }

    /// Streams the model's text output. `onText` receives the full text so far.
    /// Returns the interaction ID, which a follow-up turn can pass as `previousID`.
    @discardableResult
    static func stream(apiKey: String, input: String, system: String? = nil, previousID: String? = nil,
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

    /// Checks a key with a tiny request.
    static func test(apiKey: String) async throws {
        try await stream(apiKey: apiKey, input: "Reply with the single word OK.") { _ in }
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
        if status == 429 {
            return GeminiError(message: "Gemini's free limit is used up for now.", isRateLimited: true)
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
