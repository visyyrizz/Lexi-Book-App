import Foundation
import UIKit

struct CoverCandidate: Identifiable, Hashable {
    let coverID: Int
    let title: String
    let author: String
    /// e.g. "First published 2018" or "Oct 2018 · Avery"
    let detail: String
    var id: Int { coverID }

    /// Open Library cover sizes: S, M (~180px wide), L (~500px wide).
    func url(_ size: String) -> URL {
        URL(string: "https://covers.openlibrary.org/b/id/\(coverID)-\(size).jpg?default=false")!
    }
}

/// Finds book covers through Open Library (free, no API key).
enum BookSearchService {
    private struct SearchResponse: Decodable { let docs: [Doc] }
    private struct Doc: Decodable {
        let key: String
        let title: String
        let author_name: [String]?
        let cover_i: Int?
        let first_publish_year: Int?
        let edition_count: Int?
    }
    private struct EditionsResponse: Decodable { let entries: [Edition] }
    private struct Edition: Decodable {
        struct Language: Decodable { let key: String }
        let title: String?
        let covers: [Int]?
        let publish_date: String?
        let publishers: [String]?
        let languages: [Language]?
    }

    /// Cover options for a title, best match first: the matching book's main cover,
    /// then covers of its other English editions, then covers of other matching books.
    /// Throws on network errors; returns an empty array when nothing matches.
    static func search(_ query: String, limit: Int = 10) async throws -> [CoverCandidate] {
        var components = URLComponents(string: "https://openlibrary.org/search.json")!
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "limit", value: "8"),
            URLQueryItem(name: "fields", value: "key,title,author_name,cover_i,first_publish_year,edition_count"),
        ]
        let docs = try await fetch(SearchResponse.self, from: components.url!).docs.filter { $0.cover_i != nil }

        // Exact title matches first, the most-published of them first (usually the book people mean).
        // Everything else keeps Open Library's relevance order.
        let normalizedQuery = normalize(query)
        let ranked = docs.enumerated().sorted { a, b in
            let ea = normalize(a.element.title) == normalizedQuery, eb = normalize(b.element.title) == normalizedQuery
            if ea != eb { return ea }
            if ea { return (a.element.edition_count ?? 0) > (b.element.edition_count ?? 0) }
            return a.offset < b.offset
        }.map(\.element)
        guard let top = ranked.first else { return [] }

        var result: [CoverCandidate] = []
        var seen = Set<Int>()
        func add(_ id: Int?, _ title: String, _ author: String, _ detail: String) {
            guard let id, id > 0, result.count < limit, seen.insert(id).inserted else { return }
            result.append(CoverCandidate(coverID: id, title: title, author: author, detail: detail))
        }

        let topAuthor = top.author_name?.first ?? ""
        let firstPublished = top.first_publish_year.map { "First published \($0)" } ?? ""
        // If the book is listed under another title (e.g. the original-language one), its
        // editions with the title you typed come first and the main cover follows them.
        let titleMatches = normalize(top.title) == normalizedQuery
        if titleMatches { add(top.cover_i, top.title, topAuthor, firstPublished) }

        if let url = URL(string: "https://openlibrary.org\(top.key)/editions.json?limit=50"),
           let editions = try? await fetch(EditionsResponse.self, from: url).entries {
            for edition in editions where result.count < 7 {
                let languages = edition.languages?.map(\.key) ?? []
                guard languages.isEmpty || languages.contains("/languages/eng") else { continue }
                // Untagged translations slip through the language check; require the same title.
                if let title = edition.title.map(normalize),
                   !title.hasPrefix(normalize(top.title)), !title.hasPrefix(normalizedQuery) { continue }
                let detail = [edition.publish_date, edition.publishers?.first].compactMap { $0 }.joined(separator: " · ")
                add(edition.covers?.first, edition.title ?? top.title, topAuthor, detail)
            }
        }

        if !titleMatches { add(top.cover_i, top.title, topAuthor, firstPublished) }
        for doc in ranked.dropFirst() {
            add(doc.cover_i, doc.title, doc.author_name?.first ?? "",
                doc.first_publish_year.map { "First published \($0)" } ?? "")
        }
        return result
    }

    /// Downloads the large cover (falling back to medium) and prepares it for storage.
    static func downloadCover(_ candidate: CoverCandidate) async throws -> Data {
        for size in ["L", "M"] {
            if let data = try? await fetchData(candidate.url(size)), let prepared = CoverImage.prepared(data) {
                return prepared
            }
        }
        throw URLError(.cannotDecodeContentData)
    }

    private static func normalize(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private static func fetchData(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Lexi/1.0 (personal reading app)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    private static func fetch<T: Decodable>(_ type: T.Type, from url: URL) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await fetchData(url))
    }
}

enum CoverImage {
    /// Downscales to at most `maxHeight` pixels tall and re-encodes as JPEG.
    static func prepared(_ data: Data, maxHeight: CGFloat = 900) -> Data? {
        guard let image = UIImage(data: data), image.size.height > 1 else { return nil }
        let scale = min(1, maxHeight / image.size.height)
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.85)
    }
}

/// Fetches covers once for books created before cover support existed.
enum CoverBackfill {
    @MainActor
    static func run(_ books: [BookList]) async {
        for book in books where book.coverData == nil && !book.coverChecked {
            // A network error stops here so it's retried on the next launch.
            guard let results = try? await BookSearchService.search(book.name) else { return }
            if let best = results.first, let data = try? await BookSearchService.downloadCover(best) {
                book.coverData = data
                if book.author.isEmpty { book.author = best.author }
            }
            book.coverChecked = true
        }
    }
}
