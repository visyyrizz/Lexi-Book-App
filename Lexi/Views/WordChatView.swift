import SwiftUI

/// Ask follow-up questions about a word.
struct WordChatView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var chat: WordChat
    @State private var input = ""
    @FocusState private var inputFocused: Bool

    private let suggestions = [
        "Explain it more simply",
        "Give me 3 more examples",
        "What are some synonyms?",
        "Is it formal or casual?",
    ]

    init(context: WordChatContext) {
        _chat = State(initialValue: WordChat(context: context))
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        contextCard
                        if chat.messages.isEmpty { suggestionList }
                        ForEach(chat.messages) { message in
                            bubble(message).id(message.id)
                        }
                        if let error = chat.errorText {
                            Text(error).font(.footnote).foregroundStyle(.red)
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding()
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: chat.messages.last?.text) {
                    withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo("bottom", anchor: .bottom) }
                }
            }
            .background(Color(.systemGroupedBackground))
            .safeAreaInset(edge: .bottom) { inputBar }
            .navigationTitle("Ask about “\(chat.context.word)”")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private var contextCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(chat.context.word).font(.system(.title3, design: .serif).weight(.semibold))
            Text(chat.context.definition).font(.subheadline).foregroundStyle(.secondary)
            Label(chat.usesGemini ? "Answers by Gemini" : "Answers by on-device AI", systemImage: "sparkles")
                .font(.caption2).foregroundStyle(.orange)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private var suggestionList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("TRY ASKING").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            FlowLayout(spacing: 8) {
                ForEach(suggestions, id: \.self) { suggestion in
                    Button(suggestion) { chat.send(suggestion) }
                        .font(.subheadline)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Color.orange.opacity(0.12), in: Capsule())
                        .foregroundStyle(.orange)
                        .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private func bubble(_ message: WordChat.Message) -> some View {
        HStack {
            if message.fromUser { Spacer(minLength: 48) }
            Group {
                if message.text.isEmpty {
                    ProgressView().padding(.vertical, 2)
                } else {
                    Text(formatted(message.text))
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(message.fromUser ? Color.orange : Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 18))
            .foregroundStyle(message.fromUser ? .white : .primary)
            .textSelection(.enabled)
            if !message.fromUser { Spacer(minLength: 32) }
        }
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Ask a question…", text: $input, axis: .vertical)
                .lineLimit(1...4)
                .focused($inputFocused)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
            Button {
                chat.send(input)
                input = ""
            } label: {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 34))
            }
            .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty || chat.isResponding)
        }
        .padding(.horizontal).padding(.vertical, 8)
        .background(.bar)
    }

    /// Renders **bold** and *italic* while keeping line breaks.
    private func formatted(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}
