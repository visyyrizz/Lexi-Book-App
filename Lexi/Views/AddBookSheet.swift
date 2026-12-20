import SwiftUI
import SwiftData
import PhotosUI

/// Creates a book, or edits one when `book` is set. Searches for covers as you type.
struct AddBookSheet: View {
    private enum Cover: Equatable {
        case none, existing
        case remote(CoverCandidate)
        case photo(Data)
    }
    private enum SearchState { case idle, searching, done, failed }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    private let book: BookList?
    private let onCreate: (BookList) -> Void

    @State private var title: String
    @State private var author: String
    @State private var authorEdited: Bool
    @State private var cover: Cover
    @State private var userPicked: Bool
    @State private var candidates: [CoverCandidate] = []
    @State private var searchState: SearchState = .idle
    @State private var photoItem: PhotosPickerItem?
    @State private var isSaving = false
    @State private var errorText: String?
    @FocusState private var titleFocused: Bool

    init(book: BookList? = nil, onCreate: @escaping (BookList) -> Void = { _ in }) {
        self.book = book
        self.onCreate = onCreate
        let hasCover = book?.coverData != nil
        _title = State(initialValue: book?.name ?? "")
        _author = State(initialValue: book?.author ?? "")
        _authorEdited = State(initialValue: !(book?.author ?? "").isEmpty)
        _cover = State(initialValue: hasCover ? .existing : .none)
        _userPicked = State(initialValue: hasCover)
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedAuthor: String { author.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var searchKey: String { authorEdited ? "\(trimmedTitle) \(trimmedAuthor)" : trimmedTitle }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    preview
                    fields
                    coverPicker
                }
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(.systemGroupedBackground))
            .navigationTitle(book == nil ? "Add Book" : "Edit Book")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button(book == nil ? "Add" : "Save") { Task { await save() } }
                            .fontWeight(.semibold)
                            .disabled(trimmedTitle.isEmpty)
                    }
                }
            }
            .task(id: searchKey) { await search(searchKey) }
            .onChange(of: photoItem) { _, item in Task { await loadPhoto(item) } }
            .onAppear { if book == nil { titleFocused = true } }
        }
    }

    // MARK: Preview

    private var preview: some View {
        VStack(spacing: 12) {
            Group {
                switch cover {
                case .remote(let candidate):
                    RemoteCoverView(url: candidate.url("L"), title: trimmedTitle)
                case .photo(let data):
                    BookCoverView(title: trimmedTitle, data: data)
                case .existing:
                    BookCoverView(title: trimmedTitle, data: book?.coverData)
                case .none:
                    BookCoverView(title: trimmedTitle.isEmpty ? "Your Book" : trimmedTitle, data: nil)
                }
            }
            .frame(width: 150)
            .shadow(color: .black.opacity(0.18), radius: 10, y: 6)
            .animation(.easeOut(duration: 0.2), value: cover)

            Group {
                if case .remote(let candidate) = cover {
                    VStack(spacing: 2) {
                        Text(candidate.title).font(.subheadline.weight(.semibold))
                        Text([candidate.author, candidate.detail].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else if case .photo = cover {
                    Text("From your Photos").font(.caption).foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .lineLimit(2)

            if let errorText {
                Text(errorText).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Fields

    private var fields: some View {
        VStack(spacing: 0) {
            TextField("Book title", text: $title)
                .font(.headline)
                .focused($titleFocused)
                .submitLabel(.done)
                .padding()
            Divider().padding(.leading)
            TextField("Author (optional)", text: Binding(get: { author }, set: { author = $0; authorEdited = true }))
                .padding()
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: Cover options

    private var coverPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("COVER").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                if searchState == .searching { ProgressView().controlSize(.small) }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        CoverFrame(cornerRadius: 6) {
                            ZStack {
                                Color(.secondarySystemGroupedBackground)
                                VStack(spacing: 6) {
                                    Image(systemName: "photo.on.rectangle").font(.title3)
                                    Text("Photos").font(.caption2.weight(.medium))
                                }
                                .foregroundStyle(.orange)
                            }
                        }
                        .frame(width: 72)
                        .overlay(selectionRing(isPhotoSelected))
                    }
                    ForEach(candidates) { candidate in
                        Button { select(candidate) } label: {
                            RemoteCoverView(url: candidate.url("M"), title: candidate.title, cornerRadius: 6)
                                .frame(width: 72)
                                .overlay(selectionRing(cover == .remote(candidate)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
            }
            if let status = statusText {
                Text(status).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var isPhotoSelected: Bool {
        if case .photo = cover { return true }
        return false
    }

    private var statusText: String? {
        switch searchState {
        case .idle: trimmedTitle.isEmpty ? "Type a title and matching covers will appear here." : nil
        case .searching: candidates.isEmpty ? "Looking for covers…" : nil
        case .done: candidates.isEmpty ? "No covers found for this title. You can pick one from Photos." : nil
        case .failed: "Couldn't search for covers. Check your connection, or pick one from Photos."
        }
    }

    private func selectionRing(_ selected: Bool) -> some View {
        RoundedRectangle(cornerRadius: 8)
            .strokeBorder(selected ? Color.orange : .clear, lineWidth: 3)
            .padding(-3)
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.body).foregroundStyle(.white, .orange)
                        .offset(x: 8, y: -8)
                }
            }
    }

    // MARK: Actions

    private func search(_ query: String) async {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard trimmedTitle.count >= 2 else {
            candidates = []
            searchState = .idle
            return
        }
        try? await Task.sleep(for: .milliseconds(450))  // debounce typing
        guard !Task.isCancelled else { return }
        searchState = .searching
        do {
            let results = try await BookSearchService.search(query)
            guard !Task.isCancelled else { return }
            candidates = results
            searchState = .done
            if !userPicked {
                cover = results.first.map { .remote($0) } ?? .none
                if !authorEdited { author = results.first?.author ?? "" }
            }
        } catch {
            guard !Task.isCancelled else { return }
            searchState = .failed
        }
    }

    private func select(_ candidate: CoverCandidate) {
        cover = .remote(candidate)
        userPicked = true
        errorText = nil
        if !authorEdited { author = candidate.author }
    }

    private func loadPhoto(_ item: PhotosPickerItem?) async {
        guard let item, let data = try? await item.loadTransferable(type: Data.self),
              let prepared = CoverImage.prepared(data) else { return }
        cover = .photo(prepared)
        userPicked = true
        errorText = nil
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let data: Data?
        switch cover {
        case .none: data = nil
        case .existing: data = book?.coverData
        case .photo(let photo): data = photo
        case .remote(let candidate):
            do {
                data = try await BookSearchService.downloadCover(candidate)
            } catch {
                errorText = "Couldn't download this cover. Check your connection or choose a photo."
                return
            }
        }

        let target = book ?? BookList(name: trimmedTitle)
        target.name = trimmedTitle
        target.author = trimmedAuthor
        target.coverData = data
        target.coverChecked = true
        if book == nil {
            context.insert(target)
            onCreate(target)
        }
        try? context.save()
        dismiss()
    }
}
