import CoreGraphics
import Foundation
import NaturalLanguage

struct ScanSelection: Identifiable {
    let id = UUID()
    let word: String
    let sentence: String
}

/// A recognized line of text with its on-screen geometry.
struct ScannedLine {
    let text: String
    let topLeft: CGPoint
    let topRight: CGPoint
    let bottomRight: CGPoint
    let bottomLeft: CGPoint
    /// Character range of each word in `text` and its on-screen rect.
    var words: [(range: Range<Int>, rect: CGRect)] = []

    var rect: CGRect {
        let xs = [topLeft.x, topRight.x, bottomRight.x, bottomLeft.x]
        let ys = [topLeft.y, topRight.y, bottomRight.y, bottomLeft.y]
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }
}

enum TextContext {
    /// Finds the tapped word and its surrounding sentence from the lines currently on screen.
    static func selection(at point: CGPoint, lines: [ScannedLine]) -> (selection: ScanSelection, wordRect: CGRect?)? {
        // 1. The line under the finger (with some tolerance).
        let hit = lines
            .map { ($0, distance(from: point, to: $0.rect)) }
            .filter { $0.1 < 24 }
            .min { $0.1 < $1.1 }?.0
        guard let picked = hit else { return nil }

        // 2. Lines in the same column, in reading order.
        let column = lines.filter { overlap($0.rect, picked.rect) >= 0.5 }
            .sorted { a, b in
                abs(a.rect.midY - b.rect.midY) < min(a.rect.height, b.rect.height) / 2
                    ? a.rect.minX < b.rect.minX : a.rect.midY < b.rect.midY
            }

        // 3. Join them, repairing words hyphenated across line breaks.
        var joined = ""
        var pickedStart = 0
        for line in column {
            let text = line.text
            if joined.hasSuffix("-"), let first = text.first, first.isLowercase {
                joined.removeLast()
            } else if !joined.isEmpty {
                joined += " "
            }
            if line.rect == picked.rect && line.text == picked.text { pickedStart = joined.count }
            joined += text
        }

        // 4. Character offset of the tap: use the word box under the finger when Vision provided one.
        var wordRect: CGRect?
        let offset: Int
        if let word = picked.words.min(by: { distance(from: point, to: $0.rect) < distance(from: point, to: $1.rect) }) {
            wordRect = word.rect
            offset = pickedStart + word.range.lowerBound
        } else {
            let dir = CGPoint(x: picked.topRight.x - picked.topLeft.x, y: picked.topRight.y - picked.topLeft.y)
            let len2 = max(dir.x * dir.x + dir.y * dir.y, 1)
            let t = ((point.x - picked.topLeft.x) * dir.x + (point.y - picked.topLeft.y) * dir.y) / len2
            offset = pickedStart + Int((min(max(t, 0), 1) * CGFloat(picked.text.count)).rounded())
        }

        guard let selection = selection(in: joined, characterOffset: offset) else { return nil }
        return (selection, wordRect)
    }

    static func selection(in text: String, characterOffset: Int) -> ScanSelection? {
        guard !text.isEmpty else { return nil }
        let target = text.index(text.startIndex, offsetBy: min(max(characterOffset, 0), text.count - 1))

        let wordTokenizer = NLTokenizer(unit: .word)
        wordTokenizer.string = text
        var best: (Range<String.Index>, Int)?
        wordTokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let d = range.contains(target) ? 0 : min(
                abs(text.distance(from: range.lowerBound, to: target)),
                abs(text.distance(from: range.upperBound, to: target)))
            if best == nil || d < best!.1 { best = (range, d) }
            return true
        }
        guard let wordRange = best?.0 else { return nil }

        let sentenceTokenizer = NLTokenizer(unit: .sentence)
        sentenceTokenizer.string = text
        let sentenceRange = sentenceTokenizer.tokenRange(at: wordRange.lowerBound)
        let sentence = String(text[sentenceRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        return ScanSelection(word: String(text[wordRange]), sentence: sentence)
    }

    static func clean(_ token: String) -> String {
        token.trimmingCharacters(in: CharacterSet.punctuationCharacters
            .union(.symbols).union(.whitespacesAndNewlines))
    }

    private static func distance(from p: CGPoint, to r: CGRect) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX)
        let dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return hypot(dx, dy)
    }

    private static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let w = min(a.maxX, b.maxX) - max(a.minX, b.minX)
        return max(w, 0) / max(min(a.width, b.width), 1)
    }
}
