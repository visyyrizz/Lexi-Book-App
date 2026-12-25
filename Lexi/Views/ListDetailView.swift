import SwiftUI
import SwiftData

struct ListDetailView: View {
    @Environment(\.modelContext) private var context
    let list: BookList
    @State private var search = ""
    @State private var editing = false
    @State private var addingWord = false
    @State private var exportFile: VocabularyFile?
    @State private var confirmDuplicates = false

    private var words: [SavedWord] {
        let sorted = list.words.sorted { $0.savedAt > $1.savedAt }
        guard !search.isEmpty else { return sorted }
        return sorted.filter { $0.word.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        List {
            Section {
                header
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
            }
            if list.words.isEmpty {
                ContentUnavailableView("No words yet", systemImage: "text.magnifyingglass",
                                       description: Text("Scan a word in this book and save it here."))
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(words) { word in
                        NavigationLink {
                            WordDetailView(word: word)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(word.word).font(.system(.headline, design: .serif))
                                Text(word.definition).font(.subheadline)
                                    .foregroundStyle(.secondary).lineLimit(2)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .onDelete { offsets in
                        let current = words
                        offsets.forEach { context.delete(current[$0]) }
                    }
                }
            }
        }
        .searchable(text: $search, prompt: "Search words")
        .navigationTitle(list.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Type a Word", systemImage: "plus") { addingWord = true }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis") {
                    Button("Edit Book", systemImage: "pencil") { editing = true }
                    Button("Export PDF", systemImage: "square.and.arrow.up") {
                        exportFile = VocabularyFile(books: [list], name: VocabularyFile.filename(list.name))
                    }
                    .disabled(list.words.isEmpty)
                    if list.duplicateCount > 0 {
                        Button("Remove Duplicates (\(list.duplicateCount))", systemImage: "square.on.square.dashed") {
                            confirmDuplicates = true
                        }
                    }
                }
            }
        }
        .confirmationDialog("Remove \(list.duplicateCount) duplicate \(list.duplicateCount == 1 ? "entry" : "entries")?",
                            isPresented: $confirmDuplicates, titleVisibility: .visible) {
            Button("Remove Duplicates", role: .destructive) {
                for group in list.duplicateGroups { group.dropFirst().forEach { context.delete($0) } }
                try? context.save()
            }
        } message: {
            Text("Each repeated word stays once. Lexi keeps the copy with the most revision progress.")
        }
        .sheet(isPresented: $editing) { AddBookSheet(book: list) }
        .sheet(isPresented: $addingWord) { ManualEntrySheet(preferredList: list) }
        .vocabularyExporter($exportFile)
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: 16) {
            BookCoverView(title: list.name, data: list.coverData)
                .frame(width: 96)
                .shadow(color: .black.opacity(0.18), radius: 8, y: 5)
            VStack(alignment: .leading, spacing: 4) {
                Text(list.name)
                    .font(.system(.title2, design: .serif).weight(.semibold))
                    .lineLimit(3)
                if !list.author.isEmpty {
                    Text(list.author).font(.subheadline).foregroundStyle(.secondary)
                }
                Text("\(list.words.count) \(list.words.count == 1 ? "word" : "words") saved")
                    .font(.caption.weight(.medium)).foregroundStyle(.orange)
                    .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
    }
}
