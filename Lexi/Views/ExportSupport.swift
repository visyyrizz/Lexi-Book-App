import SwiftUI
import UniformTypeIdentifiers

/// A generated PDF handed to the system "Save to Files" dialog.
struct VocabularyFile: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }
    let data: Data
    let name: String

    init(books: [BookList], name: String) {
        self.data = VocabularyPDF.make(books.map(ExportBook.init), title: books.count == 1 ? books[0].name : "My Vocabulary")
        self.name = name
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
        name = "Vocabulary"
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }

    static func filename(_ base: String) -> String {
        "\(base) – \(Date.now.formatted(.iso8601.year().month().day()))"
    }
}

extension View {
    /// Shows the Files save dialog whenever `file` is set.
    func vocabularyExporter(_ file: Binding<VocabularyFile?>) -> some View {
        modifier(VocabularyExporter(file: file))
    }
}

private struct VocabularyExporter: ViewModifier {
    @Binding var file: VocabularyFile?
    @State private var saved = false
    @State private var failed: String?

    func body(content: Content) -> some View {
        content
            .fileExporter(isPresented: Binding(get: { file != nil }, set: { if !$0 { file = nil } }),
                          document: file, contentType: .pdf,
                          defaultFilename: file?.name ?? "Vocabulary") { result in
                switch result {
                case .success: saved = true
                case .failure(let error): failed = error.localizedDescription
                }
            }
            .alert("Saved to Files", isPresented: $saved) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Open the Files app to read your vocabulary anytime.")
            }
            .alert("Couldn't save", isPresented: Binding(get: { failed != nil }, set: { if !$0 { failed = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(failed ?? "")
            }
    }
}
