import Foundation

/// GIF search through KLIPY. Only the query, page, page size, content filter
/// and formats are sent, never a customer ID or locale.
public struct KlipyGIFProvider: GIFProviding {
    public static let pageSize = 30
    private static let previewLimit = 16 * 1024

    public let searchPlaceholder = "Search KLIPY"
    public let attribution = "Powered by KLIPY"

    private let key: String
    private let transport: GIFTransport

    public init?(key: String, transport: @escaping GIFTransport = GIFNetwork.transport) {
        guard KlipyAPI.isValidKey(key) else { return nil }
        self.key = key
        self.transport = transport
    }

    public func trending(page: Int) async throws -> GIFPage {
        try await load(Self.request(key: key, path: "gifs/trending", query: nil, page: page))
    }

    public func search(_ query: String, page: Int) async throws -> GIFPage {
        try await load(Self.request(key: key, path: "gifs/search", query: query, page: page))
    }

    public func allowsMedia(_ url: URL) -> Bool {
        Self.isMediaURL(url)
    }

    public static func request(key: String, path: String, query: String?, page: Int) -> URLRequest {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.klipy.com"
        components.percentEncodedPath = "/api/v1/\(encode(key))/\(path)"
        var items: [(String, String)] = []
        if let query { items.append(("q", encode(query))) }
        items += [
            ("page", String(page)),
            ("per_page", String(pageSize)),
            ("content_filter", "medium"),
            ("format_filter", "gif,jpg"),
        ]
        components.percentEncodedQueryItems = items.map { URLQueryItem(name: $0.0, value: $0.1) }
        return URLRequest(url: components.url!)
    }

    public static func decode(_ data: Data, response: URLResponse) throws -> GIFPage {
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw GIFError.badResponse }
        switch status {
        case 200..<300: break
        case 401, 403: throw GIFError.invalidKey
        case 429: throw GIFError.rateLimited
        case 404 where (try? JSONDecoder().decode(Status.self, from: data))?.result == false:
            // KLIPY answers an unknown key with its own 404.
            throw GIFError.invalidKey
        default: throw GIFError.server(status)
        }
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data), envelope.result else {
            throw GIFError.badResponse
        }
        let page = envelope.data
        var next: Int?
        if page.has_next == true, let current = page.current_page, current < Int.max {
            next = current + 1
        }
        return GIFPage(items: page.data.compactMap { $0.value.flatMap(item) }, nextPage: next)
    }

    private func load(_ request: URLRequest) async throws -> GIFPage {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport(request)
        } catch let error as CancellationError {
            throw error
        } catch let error as URLError {
            switch error.code {
            case .cancelled:
                throw CancellationError()
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
                 .dnsLookupFailed, .timedOut, .dataNotAllowed, .internationalRoamingOff, .callIsActive:
                throw GIFError.offline
            default:
                throw GIFError.badResponse
            }
        } catch let error as GIFError {
            throw error
        } catch {
            throw GIFError.badResponse
        }
        return try Self.decode(data, response: response)
    }

    private static func encode(_ text: String) -> String {
        let unreserved = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
        )
        return text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }

    static func isMediaURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              let host = url.host?.lowercased(),
              host.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == ".") })
        else { return false }
        return host == "klipy.com" || host.hasSuffix(".klipy.com")
    }

    private static func item(_ raw: Item) -> GIFItem? {
        guard raw.type?.value != "ad", let file = raw.file,
              let thumbnail = media(file.sm?.value?.gif?.value ?? file.xs?.value?.gif?.value),
              let full = media(file.md?.value?.gif?.value ?? file.hd?.value?.gif?.value
                  ?? file.sm?.value?.gif?.value)
        else { return nil }
        return GIFItem(
            id: raw.id.text, title: raw.title?.value ?? "", thumbnail: thumbnail, full: full,
            placeholder: raw.blur_preview?.value.flatMap(preview)
        )
    }

    private static func media(_ raw: Media?) -> GIFMedia? {
        guard let raw, let url = URL(string: raw.url), isMediaURL(url),
              raw.width > 0, raw.height > 0
        else { return nil }
        return GIFMedia(url: url, width: raw.width, height: raw.height, byteCount: raw.size?.value)
    }

    private static func preview(_ text: String) -> Data? {
        let marker = ";base64,"
        // Base64 is four characters for three bytes, so longer text is too big to decode.
        guard text.hasPrefix("data:image/"), text.utf8.count <= previewLimit * 4 / 3 + 128,
              let range = text.range(of: marker),
              let data = Data(base64Encoded: String(text[range.upperBound...])),
              !data.isEmpty, data.count <= previewLimit
        else { return nil }
        return data
    }

    // MARK: Wire format

    /// A value that is missing rather than fatal when it has the wrong shape.
    private struct Lossy<Value: Decodable>: Decodable {
        let value: Value?

        init(from decoder: Decoder) {
            value = try? Value(from: decoder)
        }
    }

    private struct Status: Decodable {
        let result: Bool
    }

    private struct Envelope: Decodable {
        struct Page: Decodable {
            let data: [Lossy<Item>]
            let current_page: Int?
            let has_next: Bool?
        }

        let result: Bool
        let data: Page
    }

    private struct Item: Decodable {
        let id: ID
        let title: Lossy<String>?
        let type: Lossy<String>?
        let file: Files?
        let blur_preview: Lossy<String>?
    }

    private struct ID: Decodable {
        let text: String

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let number = try? container.decode(Int64.self) {
                text = String(number)
            } else {
                text = try container.decode(String.self)
                guard !text.isEmpty else {
                    throw DecodingError.dataCorruptedError(in: container, debugDescription: "Empty ID")
                }
            }
        }
    }

    private struct Files: Decodable {
        let hd, md, sm, xs: Lossy<Formats>?
    }

    private struct Formats: Decodable {
        let gif: Lossy<Media>?
    }

    private struct Media: Decodable {
        let url: String
        let width: Int
        let height: Int
        let size: Lossy<Int>?
    }
}
