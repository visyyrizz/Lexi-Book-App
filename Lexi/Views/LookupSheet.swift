import SwiftUI
import SwiftData

@MainActor
@Observable
final class LookupModel {
    var word: String
    let sentence: String
    var entry: DictionaryEntry?
    /// Streamed from the on-device model.
    var aiDefinition: String?
    var contextualMeaning: String?
    var exampleSentence: String?
    var isLoadingEntry = true
    var isLoadingInsight = true
    var insightError: String?
    var insightSource: InsightSource?
    var insightNote: String?
    var switchNotice: String?
    private var task: Task<Void, Never>?

    init(selection: ScanSelection) {
        word = TextContext.clean(selection.word)
        sentence = selection.sentence
    }

    /// The AI-written definition, falling back to the dictionary's wording.
    var definition: String {
        if let aiDefinition, !aiDefinition.isEmpty { return aiDefinition }
        return entry?.definition ?? ""
    }
    var isLoading: Bool { isLoadingEntry || isLoadingInsight }
    var canSave: Bool { !isLoading && !definition.isEmpty }

    private var dictionaryTask: Task<DictionaryEntry?, Never>?
    private var generation = 0

    func load(_ newWord: String? = nil) {
        task?.cancel(); dictionaryTask?.cancel()
        generation += 1
        let gen = generation
        if let newWord { word = TextContext.clean(newWord) }
        entry = nil; aiDefinition = nil; contextualMeaning = nil; exampleSentence = nil; insightError = nil
        insightSource = nil; insightNote = nil; switchNotice = nil
        isLoadingEntry = true; isLoadingInsight = true
        let word = word, sentence = sentence

        // The dictionary and the AI run at the same time; the dictionary text shows as soon as it arrives.
        let dictionary = Task { await DictionaryService.lookup(word) }
        dictionaryTask = dictionary
        Task {
            let entry = await dictionary.value
            guard gen == generation else { return }
            self.entry = entry
            isLoadingEntry = false
        }
        task = Task {
            do {
                let result = try await InsightService.stream(word: word, sentence: sentence,
                                                             senses: { await dictionary.value?.senses ?? [] }) { draft in
                    guard gen == generation else { return }
                    aiDefinition = draft.definition
                    contextualMeaning = draft.contextualMeaning
                    exampleSentence = draft.exampleSentence
                }
                if gen == generation {
                    insightSource = result.source
                    insightNote = result.note
                    withAnimation(.spring(duration: 0.35)) { switchNotice = result.switchNotice }
                }
            } catch {
                if gen == generation, !(error is CancellationError) { insightError = error.localizedDescription }
            }
            if gen == generation { isLoadingInsight = false }
        }
    }
}

struct LookupSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \BookList.createdAt, order: .reverse) private var lists: [BookList]
    @AppStorage("lastListID") private var lastListID = ""
    @State private var model: LookupModel
    @State private var savedTo: String?
    @State private var showNewList = false
    @State private var showChat = false

    private let preferredList: BookList?

    init(selection: ScanSelection, preferredList: BookList? = nil) {
        _model = State(initialValue: LookupModel(selection: selection))
        self.preferredList = preferredList
    }

    private var hasSentence: Bool { !model.sentence.isEmpty }

    /// The saved copy of this word in `list`, if any.
    private func existing(in list: BookList?) -> SavedWord? { list?.savedWord(matching: model.word) }

    private var defaultList: BookList? {
        preferredList ?? lists.first { $0.id.uuidString == lastListID } ?? lists.first
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let notice = model.switchNotice {
                        Label(notice, systemImage: "arrow.triangle.2.circlepath")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.orange)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    header
                    meaningSection
                    if hasSentence {
                        contextCard
                        sentenceCard
                    }
                    if let example = model.exampleSentence, !example.isEmpty {
                        InfoCard(title: "Example", text: example, italic: true)
                    }
                    if !model.isLoading && !model.definition.isEmpty {
                        Button { showChat = true } label: {
                            Label("Ask about this word", systemImage: "bubble.left.and.text.bubble.right")
                                .frame(maxWidth: .infinity, minHeight: 40)
                        }
                        .buttonStyle(.bordered)
                    }
                    if let source = model.insightSource {
                        VStack(alignment: .leading, spacing: 2) {
                            Label(source.label, systemImage: "sparkles")
                            if let note = model.insightNote { Text(note) }
                        }
                        .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .padding([.horizontal, .top])
                .padding(.bottom, 8)
            }
            saveBar
        }
        .background(Color(.systemGroupedBackground))
        .task { model.load() }
        .sheet(isPresented: $showNewList) {
            AddBookSheet { save(to: $0) }
        }
        .sheet(isPresented: $showChat) {
            WordChatView(context: WordChatContext(
                word: model.word, sentence: model.sentence, definition: model.definition,
                contextualMeaning: model.contextualMeaning ?? ""))
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.word)
                .font(.system(size: 34, weight: .semibold, design: .serif))
            HStack(spacing: 10) {
                SpeakerButton(word: model.word, audioURL: model.entry?.audioURL)
                if let phonetic = model.entry?.phonetic {
                    Text(phonetic).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private var meaningSection: some View {
        let title = model.entry?.partOfSpeech ?? "Meaning"
        if let ai = model.aiDefinition, !ai.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                InfoCard(title: title, text: ai)
                if let dictionary = model.entry?.definition {
                    DisclosureGroup {
                        Text(dictionary)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                    } label: {
                        Text("Dictionary definition").font(.footnote.weight(.medium))
                    }
                    .padding(.horizontal, 4)
                }
            }
        } else if let dictionary = model.entry?.definition {
            // Show the dictionary wording right away while the AI writes a clearer one.
            VStack(alignment: .leading, spacing: 8) {
                InfoCard(title: title, text: dictionary)
                if model.isLoadingInsight {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Writing a clearer explanation…").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 4)
                }
            }
        } else if model.isLoadingEntry || model.isLoadingInsight {
            LoadingRow(text: "Looking up “\(model.word)”…")
        } else {
            Text(hasSentence ? "No dictionary entry found. Tap a different word below if the scan picked the wrong one."
                             : "No dictionary entry found. Check the spelling and try again.")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        if let error = model.insightError {
            Text(error).font(.footnote).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var contextCard: some View {
        if let meaning = model.contextualMeaning, !meaning.isEmpty {
            InfoCard(title: "In this sentence", text: meaning, highlight: true)
        } else if model.isLoadingInsight && model.insightError == nil {
            LoadingRow(text: "Reading the sentence…", highlight: true)
        }
    }

    private var sentenceCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("FROM THE BOOK").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            FlowLayout(spacing: 4) {
                ForEach(Array(model.sentence.split(separator: " ").enumerated()), id: \.offset) { _, token in
                    let cleaned = TextContext.clean(String(token))
                    let isSelected = cleaned.caseInsensitiveCompare(model.word) == .orderedSame
                    Button {
                        if !cleaned.isEmpty && !isSelected { model.load(cleaned) }
                    } label: {
                        Text(String(token))
                            .italic()
                            .padding(.horizontal, 3)
                            .background(isSelected ? Color.orange.opacity(0.3) : .clear,
                                        in: RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("Wrong word? Tap another one.").font(.caption).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private var saveBar: some View {
        HStack(spacing: 10) {
            if let savedTo {
                Label("Saved to \(savedTo)", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(.green)
            } else {
                Button {
                    if let list = defaultList { save(to: list) } else { showNewList = true }
                } label: {
                    Group {
                        if model.canSave, let list = defaultList, existing(in: list) != nil {
                            Label("Already saved in \(list.name)", systemImage: "checkmark.circle")
                        } else if model.canSave {
                            Label(defaultList.map { "Save to \($0.name)" } ?? "Save to a new book",
                                  systemImage: "plus.circle.fill")
                        } else {
                            ProgressView()
                        }
                    }
                    .font(.headline)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canSave || existing(in: defaultList) != nil)

                Menu {
                    ForEach(lists) { list in
                        if existing(in: list) != nil {
                            Button("\(list.name) (already saved)", systemImage: "checkmark") {}.disabled(true)
                        } else {
                            Button(list.name) { save(to: list) }
                        }
                    }
                    Button("New Book…", systemImage: "plus") { showNewList = true }
                } label: {
                    Image(systemName: "books.vertical")
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.bordered)
                .disabled(!model.canSave)
            }
        }
        .padding()
        .background(.bar)
    }

    private func save(to list: BookList) {
        guard existing(in: list) == nil else { return }  // never add the same word twice to a book
        let saved = SavedWord(
            word: model.word,
            partOfSpeech: model.entry?.partOfSpeech ?? "",
            definition: model.definition,
            phonetic: model.entry?.phonetic ?? "",
            audioURL: model.entry?.audioURL?.absoluteString ?? "",
            contextualMeaning: hasSentence ? model.contextualMeaning ?? "" : "",
            originalSentence: model.sentence,
            exampleSentence: model.exampleSentence ?? "")
        saved.list = list
        context.insert(saved)
        lastListID = list.id.uuidString
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation { savedTo = list.name }
        Task {
            try? await Task.sleep(for: .seconds(0.9))
            dismiss()
        }
    }
}

private struct LoadingRow: View {
    let text: String
    var highlight = false

    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
            Text(text).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(highlight ? Color.orange.opacity(0.1) : Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 14))
    }
}
