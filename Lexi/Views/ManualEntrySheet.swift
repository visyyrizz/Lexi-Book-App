import SwiftUI

/// Type a word (and optionally its sentence) instead of scanning it, then look it up as usual.
struct ManualEntrySheet: View {
    var preferredList: BookList?
    @Environment(\.dismiss) private var dismiss
    @State private var word = ""
    @State private var sentence = ""
    @State private var selection: ScanSelection?
    @FocusState private var focusedField: Field?

    private enum Field { case word, sentence }
    private var trimmedWord: String { TextContext.clean(word) }

    var body: some View {
        if let selection {
            LookupSheet(selection: selection, preferredList: preferredList)
        } else {
            NavigationStack {
                Form {
                    Section {
                        TextField("Word", text: $word)
                            .font(.system(.title3, design: .serif).weight(.semibold))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focusedField, equals: .word)
                            .submitLabel(.next)
                            .onSubmit { focusedField = .sentence }
                    }
                    Section {
                        TextField("Type or paste the sentence", text: $sentence, axis: .vertical)
                            .lineLimit(3...6)
                            .focused($focusedField, equals: .sentence)
                    } header: {
                        Text("Sentence from the book")
                    } footer: {
                        Text("Optional. Adding it gives you the meaning that fits the context.")
                    }
                }
                .navigationTitle("Type a Word")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Look Up") { lookUp() }
                            .fontWeight(.semibold)
                            .disabled(trimmedWord.isEmpty)
                    }
                }
                .onAppear { focusedField = .word }
            }
        }
    }

    private func lookUp() {
        let context = sentence.split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        withAnimation { selection = ScanSelection(word: trimmedWord, sentence: context) }
    }
}
