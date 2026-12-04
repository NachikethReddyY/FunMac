import Foundation

public struct GIFMedia: Hashable, Sendable {
    public let url: URL
    public let width: Int
    public let height: Int
    public let byteCount: Int?

    public init(url: URL, width: Int, height: Int, byteCount: Int? = nil) {
        self.url = url
        self.width = width
        self.height = height
        self.byteCount = byteCount
    }
}

public struct GIFItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    /// Small GIF for the grid.
    public let thumbnail: GIFMedia
    /// The GIF that gets pasted.
    public let full: GIFMedia
    /// A tiny blurred still that arrives with the results.
    public let placeholder: Data?

    public init(id: String, title: String, thumbnail: GIFMedia, full: GIFMedia, placeholder: Data? = nil) {
        self.id = id
        self.title = title
        self.thumbnail = thumbnail
        self.full = full
        self.placeholder = placeholder
    }
}

public struct GIFPage: Equatable, Sendable {
    public let items: [GIFItem]
    public let nextPage: Int?

    public init(items: [GIFItem], nextPage: Int?) {
        self.items = items
        self.nextPage = nextPage
    }
}

public enum GIFError: Error, Equatable, Sendable {
    case invalidKey, rateLimited, offline, server(Int), badResponse
}

/// A GIF search service, used with the person's own key.
public protocol GIFProviding: Sendable {
    var searchPlaceholder: String { get }
    var attribution: String { get }
    func trending(page: Int) async throws -> GIFPage
    func search(_ query: String, page: Int) async throws -> GIFPage
    /// Media is only fetched from the service's own hosts.
    func allowsMedia(_ url: URL) -> Bool
}

public typealias GIFTransport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

public enum GIFNetwork {
    /// Nothing is cached or stored, and redirects are refused.
    public static let transport: GIFTransport = { request in
        try await session.data(for: request)
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 15
        return URLSession(configuration: config, delegate: RefuseRedirects(), delegateQueue: nil)
    }()
}

private final class RefuseRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

/// What the key page and the provider both need to know.
public enum KlipyAPI {
    /// The account name the key is filed under in the Keychain.
    public static let keychainAddress = "https://api.klipy.com/gifs"
    public static let keyPage = URL(string: "https://partner.klipy.com/")!

    /// The key goes in the request path, so only plain characters pass.
    public static func isValidKey(_ key: String) -> Bool {
        (8...128).contains(key.utf8.count) && key.utf8.allSatisfy {
            (0x30...0x39).contains($0) || (0x41...0x5A).contains($0)
                || (0x61...0x7A).contains($0) || $0 == 0x2D || $0 == 0x5F
        }
    }
}
