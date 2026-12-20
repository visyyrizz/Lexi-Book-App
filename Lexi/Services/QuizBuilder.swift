import Foundation

struct QuizQuestion: Identifiable {
    enum Kind {
        case meaning, word, blank, context, match

        var label: String {
            switch self {
            case .meaning: "Meaning"
            case .word: "Which word?"
            case .blank: "Fill in the blank"
            case .context: "In context"
            case .match: "Match"
            }
        }
    }

    let id = UUID()
    let kind: Kind
    /// The word being tested. For matching, all words in the set.
    let words: [SavedWord]
    let prompt: String
    let quote: String?
    let options: [String]
    /// Index of the correct option (multiple choice).
    var answer: Int = 0
    /// For matching: option index of each word's definition.
    var matchKey: [Int] = []
}

/// Builds quizzes only from the user's saved words; wrong options come from other saved words.
enum QuizBuilder {
    static let minimumWords = 4

    static func usable(_ words: [SavedWord]) -> [SavedWord] {
        words.filter { !$0.definition.isEmpty }
    }

    static func make(from scope: [SavedWord], pool allWords: [SavedWord], count: Int = 10) -> [QuizQuestion] {
        let pool = usable(allWords)
        let scope = usable(scope)
        guard pool.count >= 2, !scope.isEmpty else { return [] }

        // Favor words you get wrong and words that are due, with some randomness.
        let targets = scope
            .map { ($0, Double($0.mistakes) * 1.5 + ($0.isDue ? 1 : 0) + .random(in: 0..<2)) }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
            .prefix(count)

        let kinds: [QuizQuestion.Kind] = [.meaning, .blank, .context, .word]
        var questions: [QuizQuestion] = []
        for (i, word) in targets.enumerated() {
            for k in 0..<kinds.count {
                if let q = question(kinds[(i + k) % kinds.count], for: word, pool: pool) {
                    questions.append(q)
                    break
                }
            }
        }
        if pool.count >= minimumWords, let match = matching(scope: scope, pool: pool) {
            questions.insert(match, at: questions.count / 2)
            if questions.count > count { questions.removeLast() }
        }
        return questions
    }

    // MARK: Question types

    private static func question(_ kind: QuizQuestion.Kind, for w: SavedWord, pool: [SavedWord]) -> QuizQuestion? {
        switch kind {
        case .meaning:
            return choice(kind, w, prompt: "What does “\(w.word)” mean?", quote: nil,
                          correct: redact(w.definition, w.word),
                          wrong: distractors(for: w, pool: pool) { redact($0.definition, $0.word) })
        case .word:
            return choice(kind, w, prompt: "Which word means…", quote: redact(w.definition, w.word),
                          correct: w.word, wrong: distractors(for: w, pool: pool) { $0.word })
        case .blank:
            guard let sentence = [w.originalSentence, w.exampleSentence].compactMap({ blanked($0, w.word) }).first
            else { return nil }
            return choice(kind, w, prompt: "Which word completes the sentence?", quote: sentence,
                          correct: w.word, wrong: distractors(for: w, pool: pool) { $0.word })
        case .context:
            guard !w.contextualMeaning.isEmpty, !w.originalSentence.isEmpty else { return nil }
            return choice(kind, w, prompt: "What does “\(w.word)” mean in this sentence?", quote: w.originalSentence,
                          correct: redact(w.contextualMeaning, w.word),
                          wrong: distractors(for: w, pool: pool) {
                              redact($0.contextualMeaning.isEmpty ? $0.definition : $0.contextualMeaning, $0.word)
                          })
        case .match:
            return nil
        }
    }

    private static func matching(scope: [SavedWord], pool: [SavedWord]) -> QuizQuestion? {
        var picked: [SavedWord] = []
        var seen = Set<String>()
        for w in scope.shuffled() + pool.shuffled() where picked.count < 4 {
            let key = w.word.lowercased(), def = w.definition.lowercased()
            if seen.contains(key) || seen.contains(def) { continue }
            seen.formUnion([key, def])
            picked.append(w)
        }
        guard picked.count == 4 else { return nil }
        let definitions = picked.map { redact($0.definition, $0.word) }
        let order = Array(definitions.indices).shuffled()
        let options = order.map { definitions[$0] }
        let key = definitions.indices.map { i in order.firstIndex(of: i)! }
        return QuizQuestion(kind: .match, words: picked, prompt: "Match each word to its meaning",
                            quote: nil, options: options, matchKey: key)
    }

    // MARK: Helpers

    private static func choice(_ kind: QuizQuestion.Kind, _ w: SavedWord, prompt: String, quote: String?,
                               correct: String, wrong: [String]) -> QuizQuestion? {
        guard !correct.isEmpty, !wrong.isEmpty else { return nil }
        let options = (wrong + [correct]).shuffled()
        return QuizQuestion(kind: kind, words: [w], prompt: prompt, quote: quote,
                            options: options, answer: options.firstIndex(of: correct)!)
    }

    private static func distractors(for w: SavedWord, pool: [SavedWord], count: Int = 3,
                                    value: (SavedWord) -> String) -> [String] {
        var seen: Set<String> = [value(w).lowercased()]
        var result: [String] = []
        for other in pool.shuffled() where other.word.lowercased() != w.word.lowercased() {
            let v = value(other)
            guard !v.isEmpty, !seen.contains(v.lowercased()) else { continue }
            seen.insert(v.lowercased())
            result.append(v)
            if result.count == count { break }
        }
        return result
    }

    private static func pattern(_ word: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: "\\b\(NSRegularExpression.escapedPattern(for: word))\\w*",
                                 options: .caseInsensitive)
    }

    /// Hides the word inside its own definition so options don't give the answer away.
    static func redact(_ text: String, _ word: String) -> String {
        guard let regex = pattern(word) else { return text }
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                              withTemplate: "this word")
    }

    static func blanked(_ sentence: String, _ word: String) -> String? {
        guard !sentence.isEmpty, let regex = pattern(word),
              regex.firstMatch(in: sentence, range: NSRange(sentence.startIndex..., in: sentence)) != nil
        else { return nil }
        return regex.stringByReplacingMatches(in: sentence, range: NSRange(sentence.startIndex..., in: sentence),
                                              withTemplate: "_____")
    }
}
