import SwiftUI
import SwiftData

@MainActor
@Observable
final class LookupModel {
    var word: String
    let sentence: String
    var entry: DictionaryEntry?
    var insight: WordInsight?
    var isLoadingEntry = true
    var isLoadingInsight = true
    var insightError: String?
    private var task: Task<Void, Never>?

    init(selection: ScanSelection) {
        word = TextContext.clean(selection.word)
        sentence = selection.sentence
    }

    var definition: String { entry?.definition ?? insight?.simpleDefinition ?? "" }
    var isLoading: Bool { isLoadingEntry || isLoadingInsight }
    var canSave: Bool { !isLoading && (!definition.isEmpty || insight != nil) }

    func load(_ newWord: String? = nil) {
        task?.cancel()
        if let newWord { word = TextContext.clean(newWord) }
        entry = nil; insight = nil; insightError = nil
        isLoadingEntry = true; isLoadingInsight = true
        let word = word, sentence = sentence
        task = Task {
            let entry = await DictionaryService.lookup(word)
            if Task.isCancelled { return }
            self.entry = entry
            isLoadingEntry = false
            do {
                let insight = try await InsightService.generate(word: word, sentence: sentence,
                                                                senses: entry?.senses ?? [])
                if Task.isCancelled { return }
                self.insight = insight
            } catch {
                if Task.isCancelled { return }
                insightError = error.localizedDescription
            }
            isLoadingInsight = false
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

    private let preferredList: BookList?

    init(selection: ScanSelection, preferredList: BookList? = nil) {
        _model = State(initialValue: LookupModel(selection: selection))
        self.preferredList = preferredList
    }

    private var hasSentence: Bool { !model.sentence.isEmpty }

    private var defaultList: BookList? {
        preferredList ?? lists.first { $0.id.uuidString == lastListID } ?? lists.first
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if model.isLoadingEntry {
                        ProgressView().frame(maxWidth: .infinity, alignment: .leading)
                    } else if !model.definition.isEmpty {
                        InfoCard(title: model.entry?.partOfSpeech ?? "Meaning", text: model.definition)
                    } else if model.entry == nil && !model.isLoadingInsight {
                        Text(hasSentence ? "No dictionary entry found. Tap a different word below if the scan picked the wrong one."
                                         : "No dictionary entry found. Check the spelling and try again.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    if hasSentence {
                        contextCard
                        sentenceCard
                    } else if model.isLoadingInsight {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Writing an example…").foregroundStyle(.secondary)
                        }
                    }
                    if let example = model.insight?.exampleSentence {
                        InfoCard(title: "Example", text: example, italic: true)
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

    @ViewBuilder private var contextCard: some View {
        if let meaning = model.insight?.contextualMeaning {
            InfoCard(title: "In this sentence", text: meaning, highlight: true)
        } else if model.isLoadingInsight {
            HStack(spacing: 8) {
                ProgressView()
                Text("Reading the sentence…").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
        } else if let error = model.insightError {
            Text(error).font(.footnote).foregroundStyle(.secondary)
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
                        if model.canSave {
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
                .disabled(!model.canSave)

                Menu {
                    ForEach(lists) { list in
                        Button(list.name) { save(to: list) }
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
        let saved = SavedWord(
            word: model.word,
            partOfSpeech: model.entry?.partOfSpeech ?? "",
            definition: model.definition,
            phonetic: model.entry?.phonetic ?? "",
            audioURL: model.entry?.audioURL?.absoluteString ?? "",
            contextualMeaning: hasSentence ? model.insight?.contextualMeaning ?? "" : "",
            originalSentence: model.sentence,
            exampleSentence: model.insight?.exampleSentence ?? "")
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
