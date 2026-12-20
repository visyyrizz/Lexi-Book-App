import SwiftUI

struct WordDetailView: View {
    let word: SavedWord
    @State private var showChat = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(word.word)
                        .font(.system(size: 40, weight: .semibold, design: .serif))
                    HStack(spacing: 10) {
                        SpeakerButton(word: word.word, audioURL: URL(string: word.audioURL))
                        if !word.phonetic.isEmpty { Text(word.phonetic).foregroundStyle(.secondary) }
                        if !word.partOfSpeech.isEmpty {
                            Text(word.partOfSpeech).italic().foregroundStyle(.secondary)
                        }
                    }
                }
                InfoCard(title: "Meaning", text: word.definition)
                InfoCard(title: "In this sentence", text: word.contextualMeaning, highlight: true)
                InfoCard(title: "Where you found it", text: word.originalSentence, italic: true)
                InfoCard(title: "Example", text: word.exampleSentence, italic: true)
                Button { showChat = true } label: {
                    Label("Ask about this word", systemImage: "bubble.left.and.text.bubble.right")
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(.bordered)
                if let book = word.list {
                    Text("Saved from \(book.name) on \(word.savedAt.formatted(date: .abbreviated, time: .omitted))")
                        .font(.footnote).foregroundStyle(.tertiary)
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showChat) {
            WordChatView(context: WordChatContext(
                word: word.word, sentence: word.originalSentence, definition: word.definition,
                contextualMeaning: word.contextualMeaning))
        }
    }
}

struct InfoCard: View {
    let title: String
    let text: String
    var highlight = false
    var italic = false

    var body: some View {
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(title.uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(highlight ? Color.orange : .secondary)
                Text(text)
                    .font(.body)
                    .italic(italic)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(highlight ? Color.orange.opacity(0.1) : Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

struct SpeakerButton: View {
    let word: String
    let audioURL: URL?

    var body: some View {
        Button {
            SpeechService.shared.speak(word, audioURL: audioURL)
        } label: {
            Image(systemName: "speaker.wave.2.fill")
                .font(.body)
                .frame(width: 36, height: 36)
                .background(.orange.opacity(0.15), in: Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.orange)
        .accessibilityLabel("Pronounce \(word)")
    }
}
