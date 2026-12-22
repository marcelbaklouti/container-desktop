import Foundation

/// Docker Hub’s public search, the catalog most image names come from.
nonisolated enum DockerHub {
    struct Repository: Decodable, Identifiable, Hashable, Sendable {
        let repoName: String
        let shortDescription: String
        let starCount: Int
        let pullCount: Int
        let isOfficial: Bool

        var id: String { repoName }
    }

    struct Tag: Decodable, Identifiable, Hashable, Sendable {
        struct Image: Decodable, Hashable, Sendable {
            let architecture: String?
            let size: Int?
        }

        let name: String
        let fullSize: Int?
        let images: [Image]?
        let lastUpdated: String?

        var id: String { name }
        private var native: Image? { images?.first { $0.architecture == "arm64" } }
        var isIntelOnly: Bool { native == nil && images?.contains { $0.architecture == "amd64" } == true }
        /// What this Mac would download, rather than the size of whichever platform comes first.
        var nativeSize: Int? { native?.size ?? fullSize }
    }

    /// What Docker Hub knows about a single image, for one that wasn’t found by searching.
    struct Details: Decodable, Sendable {
        let pullCount: Int?
        let starCount: Int?
    }

    private struct Page<Item: Decodable>: Decodable {
        let results: [Item]
    }

    static func search(_ query: String) async throws -> [Repository] {
        try await fetch("search/repositories/", [URLQueryItem(name: "query", value: query), URLQueryItem(name: "page_size", value: "25")])
    }

    static func tags(of repository: String, matching name: String = "") async throws -> [Tag] {
        var query = [URLQueryItem(name: "page_size", value: "50"), URLQueryItem(name: "ordering", value: "last_updated")]
        if !name.isEmpty { query.append(URLQueryItem(name: "name", value: name)) }
        let recent: [Tag] = try await fetch("repositories/\(path(of: repository))/tags", query)
        return ordered(recent, first: name.isEmpty ? "latest" : name)
    }

    /// The version asked for, then plain numbers from the newest down, then variants such as “17-alpine”.
    static func ordered(_ tags: [Tag], first: String) -> [Tag] {
        let others = tags.filter { $0.name != first }
        let isPlain = { (tag: Tag) in tag.name.wholeMatch(of: /v?\d+(\.\d+)*/) != nil }
        return tags.filter { $0.name == first }
            + others.filter(isPlain).sorted { $0.name.compare($1.name, options: .numeric) == .orderedDescending }
            + others.filter { !isPlain($0) }
    }

    /// Official images first, then what most people use: copies of well-known images have few downloads.
    static func ranked(_ repositories: [Repository]) -> [Repository] {
        repositories.sorted { ($0.isOfficial ? 1 : 0, $0.pullCount) > ($1.isOfficial ? 1 : 0, $1.pullCount) }
    }

    static func details(of repository: String) async throws -> Details {
        try decoder.decode(Details.self, from: await data("repositories/\(path(of: repository))/", []))
    }

    static func page(of repository: String) -> URL? {
        URL(string: "https://hub.docker.com/")?.appending(path: repository.contains("/") ? "r/\(repository)" : "_/\(repository)")
    }

    private static func path(of repository: String) -> String {
        repository.contains("/") ? repository : "library/\(repository)"
    }

    private static func fetch<Item: Decodable>(_ path: String, _ query: [URLQueryItem]) async throws -> [Item] {
        try decode(await data(path, query))
    }

    private static func data(_ path: String, _ query: [URLQueryItem]) async throws -> Data {
        guard let url = URL(string: "https://hub.docker.com/v2/")?.appending(path: path).appending(queryItems: query) else { throw URLError(.badURL) }
        let (data, response) = try await URLSession.shared.data(from: url)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return data
        case 429: throw Failure(errorDescription: String(localized: "Docker Hub is getting too many requests from your network. Try again in a few minutes."))
        case 404: throw Failure(errorDescription: String(localized: "Docker Hub doesn’t have this image."))
        default: throw Failure(errorDescription: String(localized: "Docker Hub isn’t answering right now. Try again later."))
        }
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?
    }

    static func decode<Item: Decodable>(_ data: Data) throws -> [Item] {
        try decoder.decode(Page<Item>.self, from: data).results
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }
}
