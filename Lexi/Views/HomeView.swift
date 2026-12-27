import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \BookList.createdAt, order: .reverse) private var lists: [BookList]
    @State private var showScanner = false
    @State private var showAddBook = false
    @State private var editing: BookList?
    @State private var pendingDelete: BookList?
    @State private var showManualEntry = false
    @State private var exportFile: VocabularyFile?
    @State private var showSettings = false
    @AppStorage(AutoBackup.bookmarkKey) private var backupBookmark: Data?

    private let columns = [GridItem(.adaptive(minimum: 100, maximum: 150), spacing: 18, alignment: .top)]

    var body: some View {
        NavigationStack {
            Group {
                if lists.isEmpty {
                    ContentUnavailableView {
                        Label("No books yet", systemImage: "books.vertical")
                    } description: {
                        Text("Add a book you're reading, or just scan a word and add the book on the spot.")
                    } actions: {
                        Button("Add Book") { showAddBook = true }.buttonStyle(.bordered)
                    }
                } else {
                    ScrollView {
                        if backupBookmark == nil && lists.contains(where: { !$0.words.isEmpty }) {
                            Button { showSettings = true } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "exclamationmark.icloud").font(.title3)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text("Your words aren't backed up").font(.subheadline.weight(.semibold))
                                        Text("Turn on backup so deleting Lexi can't lose them.").font(.caption)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                                }
                                .foregroundStyle(.orange)
                                .padding(12)
                                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, 20)
                            .padding(.top, 8)
                        }
                        LazyVGrid(columns: columns, spacing: 24) {
                            ForEach(lists) { list in
                                NavigationLink(value: list) { BookTile(list: list) }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button("Edit Book", systemImage: "pencil") { editing = list }
                                        Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = list }
                                    }
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .padding(.bottom, 20)
                    }
                }
            }
            .navigationTitle("My Books")
            .navigationDestination(for: BookList.self) { ListDetailView(list: $0) }
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button("Settings", systemImage: "gearshape") { showSettings = true }
                    Button("Export PDF", systemImage: "square.and.arrow.up") {
                        exportFile = VocabularyFile(books: lists.reversed(), name: VocabularyFile.filename("Lexi Vocabulary"))
                    }
                    .disabled(lists.allSatisfy { $0.words.isEmpty })
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add Book", systemImage: "plus") { showAddBook = true }
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 10) {
                    Button {
                        showScanner = true
                    } label: {
                        Label("Scan a Word", systemImage: "camera.viewfinder")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    Button {
                        showManualEntry = true
                    } label: {
                        Image(systemName: "keyboard")
                            .font(.headline)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Type a word")
                }
                .controlSize(.large)
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
            .sheet(isPresented: $showManualEntry) { ManualEntrySheet() }
            .sheet(isPresented: $showSettings) { AISettingsView() }
            .vocabularyExporter($exportFile)
            .sheet(isPresented: $showAddBook) { AddBookSheet() }
            .sheet(item: $editing) { AddBookSheet(book: $0) }
            .confirmationDialog("Delete \(pendingDelete?.name ?? "book")?",
                                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                                titleVisibility: .visible, presenting: pendingDelete) { list in
                Button("Delete Book and \(list.words.count) Words", role: .destructive) { context.delete(list) }
            } message: { _ in
                Text("This also deletes the words you saved from this book.")
            }
            .fullScreenCover(isPresented: $showScanner) { ScannerView() }
            .task { await CoverBackfill.run(lists) }
        }
    }
}

private struct BookTile: View {
    let list: BookList

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            BookCoverView(title: list.name, data: list.coverData)
                .shadow(color: .black.opacity(0.15), radius: 6, y: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(list.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                Text("\(list.words.count) \(list.words.count == 1 ? "word" : "words")")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
    }
}
