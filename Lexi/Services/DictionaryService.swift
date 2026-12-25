import Foundation
import NaturalLanguage

struct DictionaryEntry {
    var word: String
    var phonetic: String?
    var audioURL: URL?
    var partOfSpeech: String?
    /// Up to a handful of senses, each prefixed with its part of speech.
    var senses: [String]
    var definition: String? { senses.first.map { $0.components(separatedBy: ": ").dropFirst().joined(separator: ": ") } }
}

enum DictionaryService {
    private struct Raw: Decodable {
        struct Phonetic: Decodable { var text: String?; var audio: String? }
        struct Meaning: Decodable {
            struct Def: Decodable { var definition: String }
            var partOfSpeech: String
            var definitions: [Def]
        }
        var word: String
        var phonetic: String?
        var phonetics: [Phonetic]?
        var meanings: [Meaning]
    }

    static func lookup(_ word: String) async -> DictionaryEntry? {
        for candidate in candidates(for: word) {
            if let entry = await fetch(candidate) { return entry }
        }
        return nil
    }

    private static func candidates(for word: String) -> [String] {
        let lower = word.lowercased()
        var result = [lower]
        let tagger = NLTagger(tagSchemes: [.lemma])
        tagger.string = lower
        if let lemma = tagger.tag(at: lower.startIndex, unit: .word, scheme: .lemma).0?.rawValue.lowercased(),
           lemma != lower, !lemma.isEmpty {
            result.append(lemma)
        }
        return result
    }

    private static func fetch(_ word: String) async -> DictionaryEntry? {
        guard let encoded = word.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://api.dictionaryapi.dev/api/v2/entries/en/\(encoded)") else { return nil }
        guard let (data, response) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 6)),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let raws = try? JSONDecoder().decode([Raw].self, from: data),
              let first = raws.first else { return nil }

        let phonetics = raws.flatMap { $0.phonetics ?? [] }
        let phonetic = first.phonetic ?? phonetics.compactMap(\.text).first(where: { !$0.isEmpty })
        let audio = phonetics.compactMap(\.audio).first(where: { !$0.isEmpty })
            .flatMap { URL(string: $0.hasPrefix("//") ? "https:" + $0 : $0) }

        let meanings = raws.flatMap(\.meanings)
        var senses: [String] = []
        for meaning in meanings {
            for def in meaning.definitions.prefix(2) where senses.count < 6 {
                senses.append("\(meaning.partOfSpeech): \(def.definition)")
            }
        }
        guard !senses.isEmpty else { return nil }
        return DictionaryEntry(word: first.word, phonetic: phonetic, audioURL: audio,
                               partOfSpeech: meanings.first?.partOfSpeech, senses: senses)
    }
}
