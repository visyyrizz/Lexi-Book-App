import SwiftUI
import SwiftData

struct RevisionSession: Identifiable {
    enum Kind {
        case flashcards([SavedWord])
        case quiz([QuizQuestion])
    }
    let id = UUID()
    let kind: Kind
}

struct RevisionView: View {
    @Query(sort: \BookList.createdAt, order: .reverse) private var lists: [BookList]
    @Query(sort: \SavedWord.savedAt, order: .reverse) private var allWords: [SavedWord]
    @Query(sort: \ReviewLog.date, order: .reverse) private var logs: [ReviewLog]
    @Query(sort: \QuizResult.date, order: .reverse) private var quizzes: [QuizResult]
    @State private var scopeID: UUID?
    @State private var session: RevisionSession?

    private var scopeList: BookList? { lists.first { $0.id == scopeID } }
    private var scopeName: String { scopeList?.name ?? "All Books" }
    private var words: [SavedWord] { scopeList?.words ?? allWords }
    private var due: [SavedWord] { words.filter(\.isDue).sorted { $0.dueDate < $1.dueDate } }
    private var canQuiz: Bool {
        QuizBuilder.usable(allWords).count >= QuizBuilder.minimumWords && !QuizBuilder.usable(words).isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    scopePicker
                    if words.isEmpty {
                        ContentUnavailableView("Nothing to revise yet", systemImage: "rectangle.stack",
                            description: Text("Words you save while reading will show up here for revision."))
                            .padding(.top, 40)
                    } else {
                        todayCard
                        quizCard
                        progressSection
                        if !due.isEmpty { dueSection }
                        weakSection
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Revise")
            .navigationDestination(for: SavedWord.self) { WordDetailView(word: $0) }
            .fullScreenCover(item: $session) { session in
                switch session.kind {
                case .flashcards(let words): FlashcardSessionView(words: words)
                case .quiz(let questions): QuizView(questions: questions, scopeName: scopeName)
                }
            }
            .onChange(of: lists.map(\.id)) { _, ids in
                if let scopeID, !ids.contains(scopeID) { self.scopeID = nil }
            }
        }
    }

    // MARK: Sections

    private var scopePicker: some View {
        HStack {
            Menu {
                Picker("Book", selection: $scopeID) {
                    Label("All Books", systemImage: "books.vertical").tag(UUID?.none)
                    ForEach(lists) { list in
                        Text(list.name).tag(Optional(list.id))
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: scopeList == nil ? "books.vertical.fill" : "book.closed.fill")
                    Text(scopeName).lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption.weight(.bold))
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(Color.orange.opacity(0.15), in: Capsule())
                .foregroundStyle(.orange)
            }
            Spacer()
            Text("\(words.count) \(words.count == 1 ? "word" : "words")")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private var todayCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("TODAY").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    if due.isEmpty {
                        Text("All caught up").font(.title2.weight(.bold))
                    } else {
                        Text("\(due.count) \(due.count == 1 ? "word" : "words") to review")
                            .font(.title2.weight(.bold))
                    }
                }
                Spacer()
                Image(systemName: due.isEmpty ? "checkmark.seal.fill" : "rectangle.on.rectangle.angled")
                    .font(.title).foregroundStyle(.orange)
            }
            if due.isEmpty {
                Text(nextDueText).font(.subheadline).foregroundStyle(.secondary)
                Button { session = RevisionSession(kind: .flashcards(words)) } label: {
                    Label("Practice all words", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(.bordered)
            } else {
                Button { session = RevisionSession(kind: .flashcards(due)) } label: {
                    Label("Start flashcards", systemImage: "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .revisionCard()
    }

    private var nextDueText: String {
        guard let next = words.map(\.dueDate).min() else { return "" }
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now),
                                                   to: Calendar.current.startOfDay(for: next)).day ?? 0
        return days <= 1 ? "Next words are due tomorrow." : "Next words are due in \(days) days."
    }

    private var quizCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "questionmark.bubble.fill")
                .font(.title2).foregroundStyle(.orange)
                .frame(width: 48, height: 48)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                Text("Quick quiz").font(.headline)
                Text(canQuiz ? "Up to 10 questions from your words"
                             : "Save at least \(QuizBuilder.minimumWords) words to unlock quizzes")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Start") {
                let questions = QuizBuilder.make(from: words, pool: allWords)
                if !questions.isEmpty { session = RevisionSession(kind: .quiz(questions)) }
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canQuiz)
        }
        .revisionCard()
    }

    private var progressSection: some View {
        let learned = words.filter(\.isLearned).count
        let streak = SRS.streak(from: logs.map(\.date))
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Progress")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                StatTile(value: "\(words.count)", label: "Words saved", icon: "books.vertical.fill", color: .orange)
                StatTile(value: "\(learned)", label: "Learned", icon: "checkmark.circle.fill", color: .green)
                StatTile(value: "\(due.count)", label: "Due today", icon: "clock.fill", color: .blue)
                StatTile(value: "\(streak)", label: streak == 1 ? "Day streak" : "Day streak",
                         icon: "flame.fill", color: .red)
            }
            WeekStrip(dates: logs.map(\.date))
            quizPerformance
        }
    }

    @ViewBuilder private var quizPerformance: some View {
        let total = quizzes.reduce(0) { $0 + $1.total }
        let correct = quizzes.reduce(0) { $0 + $1.correct }
        VStack(alignment: .leading, spacing: 10) {
            Text("QUIZ PERFORMANCE").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            if quizzes.isEmpty {
                Text("Take a quiz to see your accuracy here.").font(.subheadline).foregroundStyle(.secondary)
            } else {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(Int((Double(correct) / Double(max(total, 1)) * 100).rounded()))%")
                            .font(.title.weight(.bold)).monospacedDigit()
                        Text("accuracy over \(quizzes.count) \(quizzes.count == 1 ? "quiz" : "quizzes")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach(quizzes.prefix(7).reversed()) { quiz in
                            let ratio = Double(quiz.correct) / Double(max(quiz.total, 1))
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color.orange.opacity(0.35 + 0.65 * ratio))
                                .frame(width: 12, height: max(6, 44 * ratio))
                        }
                    }
                    .frame(height: 44, alignment: .bottom)
                }
            }
        }
        .revisionCard()
    }

    private var dueSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader("Due today")
            VStack(spacing: 0) {
                ForEach(Array(due.prefix(8).enumerated()), id: \.element.id) { index, word in
                    if index > 0 { Divider().padding(.leading) }
                    WordRow(word: word, detail: word.lastReviewed == nil ? "New" : word.list?.name ?? "")
                }
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            if due.count > 8 {
                Text("and \(due.count - 8) more").font(.footnote).foregroundStyle(.secondary).padding(.leading, 4)
            }
        }
    }

    @ViewBuilder private var weakSection: some View {
        let weak = words.filter { $0.mistakes > 0 }.sorted { $0.mistakes > $1.mistakes }.prefix(5)
        if !weak.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader("Needs practice")
                VStack(spacing: 0) {
                    ForEach(Array(weak.enumerated()), id: \.element.id) { index, word in
                        if index > 0 { Divider().padding(.leading) }
                        WordRow(word: word, detail: "Missed \(word.mistakes)×", detailColor: .red)
                    }
                }
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            }
        }
    }
}

// MARK: Components

private struct SectionHeader: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title).font(.title3.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
    }
}

private struct StatTile: View {
    let value: String
    let label: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon).foregroundStyle(color)
            Text(value).font(.title2.weight(.bold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .revisionCard()
    }
}

/// The last seven days, with a filled dot for each day you revised.
private struct WeekStrip: View {
    let dates: [Date]

    var body: some View {
        let calendar = Calendar.current
        let active = Set(dates.map { calendar.startOfDay(for: $0) })
        let today = calendar.startOfDay(for: .now)
        let days = (0..<7).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        HStack {
            ForEach(days, id: \.self) { day in
                VStack(spacing: 6) {
                    Text(day.formatted(.dateTime.weekday(.narrow)))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(day == today ? .primary : .secondary)
                    Circle()
                        .fill(active.contains(day) ? Color.orange : Color(.tertiarySystemFill))
                        .frame(width: 22, height: 22)
                        .overlay {
                            if active.contains(day) {
                                Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(.white)
                            }
                        }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .revisionCard()
    }
}

private struct WordRow: View {
    let word: SavedWord
    let detail: String
    var detailColor: Color = .secondary

    var body: some View {
        NavigationLink(value: word) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(word.word).font(.system(.body, design: .serif).weight(.semibold))
                    Text(word.definition).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Text(detail).font(.caption.weight(.medium)).foregroundStyle(detailColor)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal).padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension View {
    func revisionCard() -> some View {
        padding()
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}
