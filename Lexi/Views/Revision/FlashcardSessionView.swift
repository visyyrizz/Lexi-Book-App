import SwiftUI
import SwiftData

struct FlashcardSessionView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var queue: [SavedWord]
    @State private var index = 0
    @State private var revealed = false
    @State private var tally: [RecallGrade: Int] = [:]
    @State private var requeued: Set<PersistentIdentifier> = []

    init(words: [SavedWord]) {
        _queue = State(initialValue: words.shuffled())
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if index < queue.count {
                card(for: queue[index])
                    .id(index)
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                            removal: .move(edge: .leading).combined(with: .opacity)))
                    .padding()
                controls(for: queue[index])
            } else {
                summary
            }
        }
        .background(Color(.systemGroupedBackground))
    }

    private var header: some View {
        HStack(spacing: 14) {
            Button { finish() } label: {
                Image(systemName: "xmark").font(.body.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .background(Color(.tertiarySystemFill), in: Circle())
            }
            .buttonStyle(.plain)
            ProgressView(value: Double(min(index, queue.count)), total: Double(max(queue.count, 1)))
                .tint(.orange)
            Text("\(min(index + 1, queue.count))/\(queue.count)")
                .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
        }
        .padding(.horizontal).padding(.top, 8)
    }

    // MARK: Card

    private func card(for word: SavedWord) -> some View {
        ZStack {
            front(word).opacity(revealed ? 0 : 1)
            back(word)
                .opacity(revealed ? 1 : 0)
                .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24))
        .shadow(color: .black.opacity(0.06), radius: 12, y: 4)
        .rotation3DEffect(.degrees(revealed ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
        .onTapGesture { reveal() }
    }

    private func front(_ word: SavedWord) -> some View {
        VStack(spacing: 14) {
            if let book = word.list?.name {
                Label(book, systemImage: "book.closed").font(.caption).foregroundStyle(.secondary)
                    .padding(.top, 20)
            }
            Spacer()
            Text(word.word)
                .font(.system(size: 44, weight: .semibold, design: .serif))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.5)
            HStack(spacing: 10) {
                SpeakerButton(word: word.word, audioURL: URL(string: word.audioURL))
                if !word.phonetic.isEmpty { Text(word.phonetic).foregroundStyle(.secondary) }
            }
            Spacer()
            Label("Try to recall the meaning, then tap to reveal", systemImage: "hand.tap")
                .font(.footnote).foregroundStyle(.secondary)
                .padding(.bottom, 24)
        }
        .padding(.horizontal)
    }

    private func back(_ word: SavedWord) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(word.word).font(.system(size: 30, weight: .semibold, design: .serif))
                    HStack(spacing: 10) {
                        SpeakerButton(word: word.word, audioURL: URL(string: word.audioURL))
                        if !word.phonetic.isEmpty { Text(word.phonetic).foregroundStyle(.secondary) }
                        if !word.partOfSpeech.isEmpty { Text(word.partOfSpeech).italic().foregroundStyle(.secondary) }
                    }
                }
                CardSection(title: "Meaning", text: word.definition)
                CardSection(title: "In this sentence", text: word.contextualMeaning, accent: true)
                CardSection(title: "Where you found it", text: word.originalSentence, italic: true)
                CardSection(title: "Example", text: word.exampleSentence, italic: true)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Controls

    @ViewBuilder private func controls(for word: SavedWord) -> some View {
        Group {
            if revealed {
                HStack(spacing: 8) {
                    ForEach(RecallGrade.allCases) { grade in
                        Button { rate(grade, word) } label: {
                            VStack(spacing: 3) {
                                Text(grade.title).font(.subheadline.weight(.semibold))
                                    .lineLimit(1).minimumScaleFactor(0.8)
                                Text(SRS.label(grade, for: word)).font(.caption2).opacity(0.8)
                            }
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .background(grade.color.opacity(0.15), in: RoundedRectangle(cornerRadius: 14))
                            .foregroundStyle(grade.color)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                Button { reveal() } label: {
                    Text("Show answer").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 54)
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    private func reveal() {
        guard !revealed else { return }
        withAnimation(.spring(duration: 0.5)) { revealed = true }
    }

    private func rate(_ grade: RecallGrade, _ word: SavedWord) {
        SRS.apply(grade, to: word)
        context.insert(ReviewLog(word: word.word, source: "flashcard", correct: grade != .forgot))
        tally[grade, default: 0] += 1
        UISelectionFeedbackGenerator().selectionChanged()
        // Forgotten words come back once more at the end of the session.
        if grade == .forgot && !requeued.contains(word.persistentModelID) {
            requeued.insert(word.persistentModelID)
            queue.append(word)
        }
        withAnimation(.easeInOut(duration: 0.3)) {
            revealed = false
            index += 1
        }
        if index >= queue.count { try? context.save() }
    }

    private func finish() {
        try? context.save()
        dismiss()
    }

    // MARK: Summary

    private var summary: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "checkmark.seal.fill").font(.system(size: 64)).foregroundStyle(.orange)
            Text("Session complete").font(.title.weight(.bold))
            Text("You reviewed \(Set(queue.map(\.persistentModelID)).count) words.")
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                ForEach(RecallGrade.allCases) { grade in
                    VStack(spacing: 4) {
                        Text("\(tally[grade, default: 0])").font(.title2.weight(.bold)).monospacedDigit()
                        Text(grade.title).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(grade.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                    .foregroundStyle(grade.color)
                }
            }
            Text("Words you found hard will come back sooner.")
                .font(.footnote).foregroundStyle(.secondary)
            Spacer()
            Button { finish() } label: {
                Text("Done").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }
}

/// A titled block of text inside a flashcard or quiz explanation.
struct CardSection: View {
    let title: String
    let text: String
    var accent = false
    var italic = false

    var body: some View {
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title.uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent ? Color.orange : .secondary)
                Text(text).italic(italic).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
