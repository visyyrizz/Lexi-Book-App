import UIKit

/// Plain data for the export, so the PDF layout doesn't depend on SwiftData.
struct ExportBook {
    struct Word {
        var word, phonetic, partOfSpeech, definition, contextualMeaning, originalSentence, exampleSentence: String
        var savedAt: Date
    }
    var title: String
    var author: String
    var cover: Data?
    var words: [Word]
}

extension ExportBook {
    init(_ book: BookList) {
        self.init(title: book.name, author: book.author, cover: book.coverData,
                  words: book.words.sorted { $0.savedAt < $1.savedAt }.map {
                      Word(word: $0.word, phonetic: $0.phonetic, partOfSpeech: $0.partOfSpeech,
                           definition: $0.definition, contextualMeaning: $0.contextualMeaning,
                           originalSentence: $0.originalSentence, exampleSentence: $0.exampleSentence,
                           savedAt: $0.savedAt)
                  })
    }
}

/// Lays out a readable PDF: a title page with contents, then one section per book.
enum VocabularyPDF {
    private static let page = CGRect(x: 0, y: 0, width: 612, height: 792)  // US Letter
    private static let margin: CGFloat = 54
    private static let footerHeight: CGFloat = 24
    private static var contentWidth: CGFloat { page.width - margin * 2 }
    private static let accent = UIColor(red: 0.94, green: 0.38, blue: 0.06, alpha: 1)
    private static let secondary = UIColor(white: 0.42, alpha: 1)

    static func make(_ books: [ExportBook], title: String = "My Vocabulary") -> Data {
        let books = books.filter { !$0.words.isEmpty }
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: title, kCGPDFContextCreator as String: "Lexi"]
        let renderer = UIGraphicsPDFRenderer(bounds: page, format: format)

        return renderer.pdfData { context in
            var y: CGFloat = 0
            var pageNumber = 0

            func newPage() {
                context.beginPage()
                pageNumber += 1
                y = margin
                footer(pageNumber)
            }
            func fits(_ height: CGFloat) -> Bool { y + height <= page.height - margin - footerHeight }
            func draw(_ text: NSAttributedString, after spacing: CGFloat = 0) {
                let height = measure(text)
                if !fits(height) && y > margin { newPage() }
                text.draw(with: CGRect(x: margin, y: y, width: contentWidth, height: height),
                          options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
                y += height + spacing
            }
            func rule(after spacing: CGFloat) {
                let path = UIBezierPath()
                path.move(to: CGPoint(x: margin, y: y))
                path.addLine(to: CGPoint(x: page.width - margin, y: y))
                UIColor(white: 0.88, alpha: 1).setStroke()
                path.lineWidth = 0.5
                path.stroke()
                y += spacing
            }

            // Title page
            newPage()
            let total = books.reduce(0) { $0 + $1.words.count }
            y = 200
            draw(text(title, serif(34, bold: true)), after: 10)
            draw(text("\(total) \(total == 1 ? "word" : "words") from \(books.count) \(books.count == 1 ? "book" : "books")",
                      .systemFont(ofSize: 13), secondary), after: 4)
            draw(text("Exported from Lexi on \(Date.now.formatted(date: .long, time: .omitted))",
                      .systemFont(ofSize: 11), secondary), after: 40)
            if books.count > 1 {
                draw(text("CONTENTS", .systemFont(ofSize: 9, weight: .bold), accent), after: 8)
                for book in books {
                    draw(text("\(book.title)  ·  \(book.words.count) \(book.words.count == 1 ? "word" : "words")", serif(13)), after: 6)
                }
            }

            for book in books {
                newPage()
                header(for: book, at: &y)
                rule(after: 16)
                for word in book.words {
                    draw(entry(word), after: 10)
                    rule(after: 12)
                }
            }
        }
    }

    // MARK: Pieces

    private static func header(for book: ExportBook, at y: inout CGFloat) {
        let coverSize = CGSize(width: 72, height: 108)
        var textX = margin
        if let data = book.cover, let image = UIImage(data: data) {
            let frame = CGRect(origin: CGPoint(x: margin, y: y), size: coverSize)
            UIGraphicsGetCurrentContext()?.saveGState()
            UIBezierPath(roundedRect: frame, cornerRadius: 4).addClip()
            image.draw(in: aspectFill(image.size, in: frame))
            UIGraphicsGetCurrentContext()?.restoreGState()
            textX += coverSize.width + 18
        }
        let block = NSMutableAttributedString(attributedString: text(book.title, serif(24, bold: true)))
        if !book.author.isEmpty { block.append(text("\n" + book.author, .systemFont(ofSize: 13), secondary)) }
        block.append(text("\n\(book.words.count) \(book.words.count == 1 ? "word" : "words")",
                          .systemFont(ofSize: 11, weight: .semibold), accent))
        let width = page.width - margin - textX
        let height = ceil(block.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                             options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height)
        let textY = book.cover == nil ? y : y + max(0, coverSize.height - height)
        block.draw(with: CGRect(x: textX, y: textY, width: width, height: height),
                   options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        y += max(book.cover == nil ? 0 : coverSize.height, height) + 16
    }

    private static func entry(_ word: ExportBook.Word) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: text(word.word, serif(17, bold: true)))
        let meta = [word.phonetic, word.partOfSpeech].filter { !$0.isEmpty }.joined(separator: "  ·  ")
        if !meta.isEmpty { result.append(text("    " + meta, .systemFont(ofSize: 11), secondary)) }

        func field(_ label: String, _ value: String, italic: Bool = false, color: UIColor = secondary) {
            guard !value.isEmpty else { return }
            result.append(text("\n" + label.uppercased() + "   ", .systemFont(ofSize: 8.5, weight: .bold), color))
            let font: UIFont = italic ? serif(11.5, italic: true) : .systemFont(ofSize: 11)
            result.append(text(value, font))
        }
        field("Meaning", word.definition)
        field("In context", word.contextualMeaning, color: accent)
        field("From the book", word.originalSentence.isEmpty ? "" : "“\(word.originalSentence)”", italic: true)
        field("Example", word.exampleSentence, italic: true)

        let style = NSMutableParagraphStyle()
        style.paragraphSpacing = 5
        style.lineSpacing = 1.5
        result.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: result.length))
        return result
    }

    private static func footer(_ number: Int) {
        let y = page.height - margin + 8
        text("Lexi  ·  My Vocabulary", .systemFont(ofSize: 8.5), secondary)
            .draw(at: CGPoint(x: margin, y: y))
        let pageText = text("\(number)", .systemFont(ofSize: 8.5), secondary)
        pageText.draw(at: CGPoint(x: page.width - margin - pageText.size().width, y: y))
    }

    // MARK: Helpers

    private static func text(_ string: String, _ font: UIFont, _ color: UIColor = .black) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
    }

    private static func measure(_ text: NSAttributedString) -> CGFloat {
        ceil(text.boundingRect(with: CGSize(width: contentWidth, height: .greatestFiniteMagnitude),
                               options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height)
    }

    private static func serif(_ size: CGFloat, bold: Bool = false, italic: Bool = false) -> UIFont {
        var traits: UIFontDescriptor.SymbolicTraits = []
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        let base = UIFont.systemFont(ofSize: size).fontDescriptor.withDesign(.serif) ?? UIFont.systemFont(ofSize: size).fontDescriptor
        return UIFont(descriptor: base.withSymbolicTraits(traits) ?? base, size: size)
    }

    private static func aspectFill(_ size: CGSize, in frame: CGRect) -> CGRect {
        let scale = max(frame.width / size.width, frame.height / size.height)
        let w = size.width * scale, h = size.height * scale
        return CGRect(x: frame.midX - w / 2, y: frame.midY - h / 2, width: w, height: h)
    }
}
