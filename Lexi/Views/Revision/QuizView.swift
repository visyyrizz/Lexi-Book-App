import SwiftUI
import SwiftData

struct QuizView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    let questions: [QuizQuestion]
    let scopeName: String

    @State private var index = 0
    @State private var score = 0
    @State private var answered = false
    @State private var wasCorrect = false
    @State private var missed: [SavedWord] = []
    @State private var saved = false
    // Multiple choice
    @State private var selected: Int?
    // Matching
    @State private var pickedWord: Int?
    @State private var matched: Set<Int> = []
    @State private var matchMisses: Set<Int> = []
    @State private var wrongOption: Int?

    private var finished: Bool { index >= questions.count }

    var body: some View {
        VStack(spacing: 0) {
            header
            if finished {
                summary
            } else {
                ScrollView {
                    question(questions[index])
                        .id(questions[index].id)
                        .padding()
                }
                .scrollBounceBehavior(.basedOnSize)
                if answered { nextButton }
            }
        }
        .background(Color(.systemGroupedBackground))
    }

    private var header: some View {
        HStack(spacing: 14) {
            Button { close() } label: {
                Image(systemName: "xmark").font(.body.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .background(Color(.tertiarySystemFill), in: Circle())
            }
            .buttonStyle(.plain)
            ProgressView(value: Double(index + (answered ? 1 : 0)), total: Double(max(questions.count, 1)))
                .tint(.orange)
            Text("\(min(index + 1, questions.count))/\(questions.count)")
                .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
        }
        .padding(.horizontal).padding(.top, 8)
    }

    // MARK: Question

    @ViewBuilder private func question(_ q: QuizQuestion) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(q.kind.label.uppercased())
                .font(.caption.weight(.bold)).foregroundStyle(.orange)
            Text(q.prompt).font(.title3.weight(.semibold))
            if let quote = q.quote {
                Text(quote)
                    .font(.system(.body, design: .serif))
                    .italic(q.kind != .word)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .revisionCard()
            }
            if q.kind == .match {
                matching(q)
            } else {
                ForEach(Array(q.options.enumerated()), id: \.offset) { i, option in
                    optionButton(option, index: i, question: q)
                }
            }
            if answered { explanation(q) }
        }
    }

    private func optionButton(_ text: String, index i: Int, question q: QuizQuestion) -> some View {
        let isAnswer = i == q.answer
        let isSelected = i == selected
        let tint: Color? = !answered ? nil : isAnswer ? .green : isSelected ? .red : nil
        let isWordOption = q.kind == .word || q.kind == .blank
        return Button { choose(i, in: q) } label: {
            HStack(alignment: .top) {
                Text(text)
                    .font(isWordOption ? .system(.body, design: .serif).weight(.semibold) : .body)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let tint {
                    Image(systemName: tint == .green ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(tint)
                }
            }
            .padding()
            .background(tint?.opacity(0.14) ?? Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(tint ?? .clear, lineWidth: 1.5))
            .opacity(answered && tint == nil ? 0.5 : 1)
        }
        .buttonStyle(.plain)
        .disabled(answered)
    }

    private func matching(_ q: QuizQuestion) -> some View {
        let matchedOptions = Set(matched.map { q.matchKey[$0] })
        return VStack(alignment: .leading, spacing: 12) {
            FlowLayout(spacing: 8) {
                ForEach(Array(q.words.enumerated()), id: \.offset) { i, word in
                    let isMatched = matched.contains(i)
                    Button { if !isMatched { pickedWord = i } } label: {
                        Text(word.word)
                            .font(.system(.body, design: .serif).weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(isMatched ? Color.green.opacity(0.15)
                                        : pickedWord == i ? Color.orange : Color(.secondarySystemGroupedBackground),
                                        in: Capsule())
                            .foregroundStyle(isMatched ? Color.green : pickedWord == i ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                    .disabled(answered)
                }
            }
            Text(pickedWord == nil ? "Pick a word, then tap its meaning." : "Now tap the meaning of “\(q.words[pickedWord!].word)”.")
                .font(.footnote).foregroundStyle(.secondary)
            ForEach(Array(q.options.enumerated()), id: \.offset) { j, option in
                let done = matchedOptions.contains(j)
                let wrong = wrongOption == j
                Button { matchTap(j, in: q) } label: {
                    HStack(alignment: .top) {
                        if done, let w = q.matchKey.firstIndex(of: j) {
                            Text(q.words[w].word).font(.caption.weight(.bold)).foregroundStyle(.green)
                        }
                        Text(option).font(.subheadline).multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding()
                    .background(done ? Color.green.opacity(0.12) : wrong ? Color.red.opacity(0.15)
                                : Color(.secondarySystemGroupedBackground),
                                in: RoundedRectangle(cornerRadius: 14))
                    .opacity(done ? 0.7 : 1)
                }
                .buttonStyle(.plain)
                .disabled(done || answered)
            }
        }
    }

    @ViewBuilder private func explanation(_ q: QuizQuestion) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(wasCorrect ? "Correct" : "Not quite",
                  systemImage: wasCorrect ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.headline)
                .foregroundStyle(wasCorrect ? .green : .red)
            if q.kind == .match {
                Text(wasCorrect ? "You matched all four without a mistake."
                     : "You mixed up: \(matchMisses.sorted().map { q.words[$0].word }.joined(separator: ", ")).")
                    .font(.subheadline)
            } else {
                let w = q.words[0]
                Text(w.word).font(.system(.title3, design: .serif).weight(.semibold))
                CardSection(title: "Meaning", text: w.definition)
                CardSection(title: "In your book", text: w.contextualMeaning, accent: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .revisionCard()
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }

    private var nextButton: some View {
        Button { next() } label: {
            Text(index + 1 < questions.count ? "Next" : "See results")
                .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .padding()
    }

    // MARK: Actions

    private func choose(_ i: Int, in q: QuizQuestion) {
        selected = i
        complete(q, correct: i == q.answer, perWord: [i == q.answer])
    }

    private func matchTap(_ j: Int, in q: QuizQuestion) {
        guard let w = pickedWord else { return }
        if q.matchKey[w] == j {
            matched.insert(w)
            pickedWord = nil
            UISelectionFeedbackGenerator().selectionChanged()
            if matched.count == q.words.count {
                complete(q, correct: matchMisses.isEmpty,
                         perWord: q.words.indices.map { !matchMisses.contains($0) })
            }
        } else {
            matchMisses.insert(w)
            wrongOption = j
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            Task {
                try? await Task.sleep(for: .milliseconds(600))
                if wrongOption == j { wrongOption = nil }
            }
        }
    }

    private func complete(_ q: QuizQuestion, correct: Bool, perWord: [Bool]) {
        for (word, ok) in zip(q.words, perWord) {
            SRS.recordQuiz(correct: ok, for: word)
            context.insert(ReviewLog(word: word.word, source: "quiz", correct: ok))
            if !ok && !missed.contains(where: { $0.persistentModelID == word.persistentModelID }) {
                missed.append(word)
            }
        }
        if correct { score += 1 }
        UINotificationFeedbackGenerator().notificationOccurred(correct ? .success : .warning)
        withAnimation(.easeOut(duration: 0.2)) {
            wasCorrect = correct
            answered = true
        }
    }

    private func next() {
        withAnimation(.easeInOut(duration: 0.25)) {
            index += 1
            answered = false
            selected = nil
            pickedWord = nil
            matched = []
            matchMisses = []
            wrongOption = nil
        }
        if finished { saveResult() }
    }

    private func saveResult() {
        guard !saved else { return }
        saved = true
        context.insert(QuizResult(correct: score, total: questions.count, scope: scopeName))
        try? context.save()
    }

    private func close() {
        try? context.save()
        dismiss()
    }

    // MARK: Summary

    private var summary: some View {
        let ratio = Double(score) / Double(max(questions.count, 1))
        return ScrollView {
            VStack(spacing: 20) {
                ZStack {
                    Circle().stroke(Color.orange.opacity(0.15), lineWidth: 14)
                    Circle().trim(from: 0, to: ratio)
                        .stroke(Color.orange, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 2) {
                        Text("\(score)/\(questions.count)").font(.largeTitle.weight(.bold)).monospacedDigit()
                        Text("\(Int((ratio * 100).rounded()))%").foregroundStyle(.secondary)
                    }
                }
                .frame(width: 170, height: 170)
                .padding(.top, 30)
                Text(ratio >= 0.8 ? "Excellent work!" : ratio >= 0.5 ? "Nice progress" : "Keep practicing")
                    .font(.title2.weight(.bold))
                if missed.isEmpty {
                    Text("You didn't miss a single word.").foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("REVIEW THESE").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        ForEach(missed, id: \.persistentModelID) { word in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(word.word).font(.system(.body, design: .serif).weight(.semibold))
                                Text(word.definition).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        Text("These words are now due in your flashcards.")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .revisionCard()
                }
                Button { close() } label: {
                    Text("Done").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
        }
    }
}
