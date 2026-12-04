import Foundation
import Testing
@testable import UltraMacCore

struct KlipyGIFProviderTests {
    private static let key = "testKey_123-abc"

    private func response(_ status: Int = 200) -> HTTPURLResponse {
        HTTPURLResponse(
            url: URL(string: "https://api.klipy.com/")!, statusCode: status, httpVersion: nil, headerFields: nil
        )!
    }

    private func gif(_ name: String, host: String = "static.klipy.com") -> String {
        #"{"gif":{"url":"https://\#(host)/\#(name).gif","width":200,"height":100,"size":1234},"jpg":{}}"#
    }

    private func item(id: String = "8041071659142944", type: String = "gif", file: String? = nil,
                      preview: String = "data:image/jpeg;base64,AQID") -> String {
        let file = file ?? #"{"hd":\#(gif("hd")),"md":\#(gif("md")),"sm":\#(gif("sm")),"xs":\#(gif("xs"))}"#
        return #"{"id":\#(id),"slug":"hello-hi-662","title":"Hello","file":\#(file),"type":"\#(type)","blur_preview":"\#(preview)"}"#
    }

    private func body(_ items: [String], page: Int = 1, hasNext: Bool = true) -> Data {
        Data(#"{"result":true,"data":{"data":[\#(items.joined(separator: ","))],"current_page":\#(page),"per_page":30,"has_next":\#(hasNext)}}"#.utf8)
    }

    private func decode(_ items: [String]) throws -> [GIFItem] {
        try KlipyGIFProvider.decode(body(items), response: response()).items
    }

    private func query(_ request: URLRequest) -> [String: String] {
        let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    @Test func onlyAValidKeyMakesAProvider() {
        #expect(KlipyGIFProvider(key: "") == nil)
        #expect(KlipyGIFProvider(key: "abc/defgh") == nil)
        let provider = KlipyGIFProvider(key: Self.key)
        #expect(provider?.searchPlaceholder == "Search KLIPY")
        #expect(provider?.attribution == "Powered by KLIPY")
    }

    @Test func searchRequestSendsOnlyTheAllowedParameters() {
        let request = KlipyGIFProvider.request(key: Self.key, path: "gifs/search", query: "cat", page: 2)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.scheme == "https")
        #expect(request.url?.host == "api.klipy.com")
        #expect(request.url?.path == "/api/v1/\(Self.key)/gifs/search")
        #expect(query(request) == [
            "q": "cat", "page": "2", "per_page": "30", "content_filter": "medium", "format_filter": "gif,jpg",
        ])
    }

    @Test(arguments: ["a&b=c", "#tag", "1+1", "😀 party", "100% ?/;", "customer_id=1&locale=x"])
    func theQueryIsEncoded(text: String) {
        let request = KlipyGIFProvider.request(key: Self.key, path: "gifs/search", query: text, page: 1)
        let url = request.url!.absoluteString
        let raw = url.components(separatedBy: "?q=")[1].components(separatedBy: "&page=")[0]
        #expect(!raw.contains(where: { "&#+=?/; ".contains($0) }))
        #expect(raw.utf8.count == raw.unicodeScalars.count)
        #expect(raw.removingPercentEncoding == text)
        #expect(query(request)["q"] == text)
        #expect(query(request).count == 5)
        #expect(request.url?.fragment == nil)
    }

    @Test func trendingAndSearchUseTheirOwnPaths() async throws {
        let log = RequestLog()
        let data = body([item()])
        let ok = response()
        let provider = try #require(KlipyGIFProvider(key: Self.key) { request in
            await log.add(request)
            return (data, ok)
        })
        _ = try await provider.trending(page: 1)
        _ = try await provider.search("hi", page: 3)
        let requests = await log.requests
        #expect(requests.map { $0.url!.lastPathComponent } == ["trending", "search"])
        #expect(query(requests[0])["q"] == nil)
        #expect(query(requests[0]).count == 4)
        #expect(query(requests[1])["q"] == "hi")
        #expect(query(requests[1])["page"] == "3")
    }

    @Test func decodesAnItemAndTheNextPage() throws {
        let page = try KlipyGIFProvider.decode(body([item()], page: 4), response: response())
        #expect(page.nextPage == 5)
        let first = try #require(page.items.first)
        #expect(first.id == "8041071659142944")
        #expect(first.title == "Hello")
        #expect(first.thumbnail == GIFMedia(
            url: URL(string: "https://static.klipy.com/sm.gif")!, width: 200, height: 100, byteCount: 1234
        ))
        #expect(first.full.url.lastPathComponent == "md.gif")
        #expect(first.placeholder == Data([1, 2, 3]))
        #expect(try KlipyGIFProvider.decode(body([], hasNext: false), response: response()).nextPage == nil)
    }

    @Test func fallsBackAcrossSizes() throws {
        let smallest = try #require(try decode([item(file: #"{"hd":\#(gif("hd")),"xs":\#(gif("xs"))}"#)]).first)
        #expect(smallest.thumbnail.url.lastPathComponent == "xs.gif")
        #expect(smallest.full.url.lastPathComponent == "hd.gif")
        let small = try #require(try decode([item(file: #"{"md":{"jpg":{}},"sm":\#(gif("sm"))}"#)]).first)
        #expect(small.full.url.lastPathComponent == "sm.gif")
    }

    @Test func acceptsAStringID() throws {
        #expect(try decode([item(id: #""abc-1""#)]).first?.id == "abc-1")
    }

    @Test func skipsUnusableItemsWithoutFailingThePage() throws {
        let items = try decode([
            "42", "null", #"{"id":1}"#, #"{"id":true,"file":{}}"#,
            item(id: "2", type: "ad"),
            item(id: "3", file: #"{"md":\#(gif("md"))}"#),
            item(id: "4", file: #"{"xs":\#(gif("xs"))}"#),
            item(id: "5", file: #"{"sm":\#(gif("sm", host: "evil.com"))}"#),
            item(id: "6", file: #"{"md":\#(gif("md", host: "klipy.com.evil.com")),"sm":\#(gif("sm"))}"#),
            item(id: "7", file: #""nope""#),
            item(id: "8"),
        ])
        #expect(items.map(\.id) == ["8"])
    }

    @Test func dropsALargeOrBrokenPreview() throws {
        let limit = Data(count: 16 * 1024).base64EncodedString()
        let over = Data(count: 16 * 1024 + 1).base64EncodedString()
        let items = try decode([
            item(id: "1", preview: "data:image/jpeg;base64,\(limit)"),
            item(id: "2", preview: "data:image/jpeg;base64,\(over)"),
            item(id: "3", preview: "https://static.klipy.com/a.jpg"),
            item(id: "4", preview: "data:image/jpeg;base64,!!!"),
        ])
        #expect(items.count == 4)
        #expect(items.map { $0.placeholder?.count } == [16 * 1024, nil, nil, nil])
    }

    @Test(arguments: [
        (401, "", GIFError.invalidKey), (403, "", .invalidKey), (404, #"{"result":false}"#, .invalidKey),
        (404, "Not Found", .server(404)), (429, "", .rateLimited), (302, "", .server(302)),
        (500, "", .server(500)), (200, "not json", .badResponse), (200, #"{"result":false}"#, .badResponse),
        (200, #"{"result":true,"data":{}}"#, .badResponse),
    ])
    func mapsFailures(status: Int, text: String, expected: GIFError) {
        #expect(throws: expected) {
            try KlipyGIFProvider.decode(Data(text.utf8), response: response(status))
        }
    }

    @Test func aResponseThatIsNotHTTPIsBad() {
        let plain = URLResponse(
            url: URL(string: "https://api.klipy.com/")!, mimeType: nil, expectedContentLength: 0, textEncodingName: nil
        )
        #expect(throws: GIFError.badResponse) { try KlipyGIFProvider.decode(body([]), response: plain) }
    }

    @Test(arguments: [
        (URLError.Code.notConnectedToInternet, GIFError.offline), (.networkConnectionLost, .offline),
        (.cannotFindHost, .offline), (.timedOut, .offline), (.secureConnectionFailed, .badResponse),
    ])
    func mapsTransportErrors(code: URLError.Code, expected: GIFError) async throws {
        let provider = try #require(KlipyGIFProvider(key: Self.key) { _ in throw URLError(code) })
        await #expect(throws: expected) { try await provider.trending(page: 1) }
    }

    @Test func cancellationStaysCancellation() async throws {
        let cancelled = try #require(KlipyGIFProvider(key: Self.key) { _ in throw URLError(.cancelled) })
        await #expect(throws: CancellationError.self) { try await cancelled.trending(page: 1) }
        let task = try #require(KlipyGIFProvider(key: Self.key) { _ in throw CancellationError() })
        await #expect(throws: CancellationError.self) { try await task.search("a", page: 1) }
    }

    @Test(arguments: [
        ("https://klipy.com/a.gif", true), ("https://static.klipy.com/a.gif", true),
        ("https://STATIC.KLIPY.COM/a.gif", true), ("http://static.klipy.com/a.gif", false),
        ("https://evilklipy.com/a.gif", false), ("https://klipy.com.evil.com/a.gif", false),
        ("https://user@static.klipy.com/a.gif", false), ("https://user:pw@klipy.com/a.gif", false),
        ("https://evil.com%2F.klipy.com/a.gif", false), ("file:///tmp/a.gif", false),
        ("data:image/gif;base64,AA==", false),
    ])
    func onlyKlipyMediaIsAllowed(text: String, allowed: Bool) throws {
        let provider = try #require(KlipyGIFProvider(key: Self.key))
        #expect(provider.allowsMedia(try #require(URL(string: text))) == allowed)
    }
}

private actor RequestLog {
    private(set) var requests: [URLRequest] = []

    func add(_ request: URLRequest) {
        requests.append(request)
    }
}
