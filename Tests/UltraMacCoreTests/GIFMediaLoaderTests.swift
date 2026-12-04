import Foundation
import Testing
@testable import UltraMacCore

private func url(_ name: String) -> URL { URL(string: "https://media.example/\(name).gif")! }

/// A transport that answers only when the test says so.
private actor FakeServer {
    private(set) var requested: [URL] = []
    private(set) var cancelled: [URL] = []
    private var pending: [(id: UUID, url: URL, continuation: CheckedContinuation<(Data, Int), any Error>)] = []
    private let ignoresCancellation: Bool

    init(ignoresCancellation: Bool = false) {
        self.ignoresCancellation = ignoresCancellation
    }

    nonisolated var transport: GIFTransport {
        { request in
            let url = request.url!
            let (data, status) = try await self.receive(url)
            return (data, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }

    private func receive(_ url: URL) async throws -> (Data, Int) {
        let id = UUID()
        requested.append(url)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { pending.append((id, url, $0)) }
        } onCancel: {
            Task { await self.cancel(id) }
        }
    }

    private func cancel(_ id: UUID) {
        guard let index = pending.firstIndex(where: { $0.id == id }) else { return }
        cancelled.append(pending[index].url)
        if !ignoresCancellation { pending.remove(at: index).continuation.resume(throwing: CancellationError()) }
    }

    func answer(_ url: URL, bytes: Int = 4, status: Int = 200) {
        guard let index = pending.firstIndex(where: { $0.url == url }) else { return }
        pending.remove(at: index).continuation.resume(returning: (Data(repeating: 1, count: bytes), status))
    }
}

private func eventually(_ condition: @Sendable () async -> Bool) async {
    for _ in 0..<1000 {
        if await condition() { return }
        try? await Task.sleep(for: .milliseconds(2))
    }
    Issue.record("Timed out")
}

/// Lets callers that were just started reach the loader.
private func settle() async {
    try? await Task.sleep(for: .milliseconds(30))
}

private func loader(_ server: FakeServer, cacheLimit: Int = 1000) -> GIFMediaLoader {
    GIFMediaLoader(transport: server.transport, allows: { $0.host == "media.example" }, cacheLimit: cacheLimit)
}

struct GIFMediaByteLRUTests {
    @Test func evictsLeastRecentlyUsed() {
        var cache = ByteLRU(limit: 10)
        cache.insert(Data(count: 4), for: url("a"))
        cache.insert(Data(count: 4), for: url("b"))
        _ = cache.value(for: url("a"))
        cache.insert(Data(count: 4), for: url("c"))
        #expect(cache.value(for: url("a")) != nil)
        #expect(cache.value(for: url("b")) == nil)
        #expect(cache.value(for: url("c")) != nil)
        #expect(cache.totalBytes == 8)
    }

    @Test func refusesOversizeAndCountsReplacements() {
        var cache = ByteLRU(limit: 10)
        cache.insert(Data(count: 6), for: url("a"))
        cache.insert(Data(count: 11), for: url("b"))
        #expect(cache.value(for: url("b")) == nil)
        #expect(cache.totalBytes == 6)
        cache.insert(Data(count: 10), for: url("a"))
        #expect(cache.totalBytes == 10)
    }
}

struct GIFMediaLoaderTests {
    @Test func disallowedURLNeverReachesTransport() async {
        let server = FakeServer()
        await #expect(throws: GIFError.badResponse) {
            try await loader(server).data(for: URL(string: "https://elsewhere.example/a.gif")!, maxBytes: 100)
        }
        #expect(await server.requested.isEmpty)
    }

    @Test func sharesOneFetchThenServesFromCache() async throws {
        let server = FakeServer()
        let media = loader(server)
        let first = Task { try await media.data(for: url("a"), maxBytes: 100) }
        let second = Task { try await media.data(for: url("a"), maxBytes: 100) }
        await eventually { await server.requested.count == 1 }
        await settle()
        await server.answer(url("a"))
        #expect(try await first.value.count == 4)
        #expect(try await second.value.count == 4)
        _ = try await media.data(for: url("a"), maxBytes: 100)
        #expect(await server.requested.count == 1)
        await #expect(throws: GIFError.badResponse) { try await media.data(for: url("a"), maxBytes: 3) }
    }

    @Test(arguments: [(404, GIFError.server(404)), (302, GIFError.server(302)), (429, GIFError.rateLimited)])
    func requiresSuccessAndDoesNotCacheFailures(status: Int, error: GIFError) async {
        let server = FakeServer()
        let media = loader(server)
        for attempt in 1...2 {
            let task = Task { try await media.data(for: url("a"), maxBytes: 100) }
            await eventually { await server.requested.count == attempt }
            await server.answer(url("a"), status: status)
            await #expect(throws: error) { try await task.value }
        }
    }

    @Test func enforcesMaxBytes() async {
        let server = FakeServer()
        let media = loader(server)
        let task = Task { try await media.data(for: url("a"), maxBytes: 3) }
        await eventually { await server.requested.count == 1 }
        await server.answer(url("a"))
        await #expect(throws: GIFError.badResponse) { try await task.value }
    }

    @Test func fetchSurvivesWhileSomeoneStillWantsIt() async throws {
        let server = FakeServer()
        let media = loader(server)
        let first = Task { try await media.data(for: url("a"), maxBytes: 100) }
        let second = Task { try await media.data(for: url("a"), maxBytes: 100) }
        await eventually { await server.requested.count == 1 }
        await settle()
        first.cancel()
        await #expect(throws: CancellationError.self) { try await first.value }
        #expect(await server.cancelled.isEmpty)
        await server.answer(url("a"))
        #expect(try await second.value.count == 4)
    }

    @Test func lastCancellationCancelsTheFetch() async {
        let server = FakeServer()
        let media = loader(server)
        let task = Task { try await media.data(for: url("a"), maxBytes: 100) }
        await eventually { await server.requested.count == 1 }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        await eventually { await server.cancelled == [url("a")] }
    }

    @Test func limitsConcurrentFetchesAndDropsCancelledQueuedOnes() async throws {
        let server = FakeServer()
        let media = loader(server)
        let limit = GIFMediaLoader.maxConcurrentFetches
        var tasks: [Task<Data, any Error>] = []
        for index in 0..<limit {
            tasks.append(Task { try await media.data(for: url("\(index)"), maxBytes: 100) })
        }
        await eventually { await server.requested.count == limit }
        let unwanted = Task { try await media.data(for: url("unwanted"), maxBytes: 100) }
        await settle()
        let wanted = Task { try await media.data(for: url("wanted"), maxBytes: 100) }
        await settle()
        #expect(await server.requested.count == limit)
        unwanted.cancel()
        await #expect(throws: CancellationError.self) { try await unwanted.value }
        await server.answer(url("0"))
        await eventually { await server.requested.last == url("wanted") }
        #expect(await !server.requested.contains(url("unwanted")))
        for index in 1..<limit { await server.answer(url("\(index)")) }
        await server.answer(url("wanted"))
        for task in tasks { _ = try await task.value }
        _ = try await wanted.value
    }

    @Test func purgeCancelsAndLateCompletionDoesNotRepopulate() async throws {
        let server = FakeServer(ignoresCancellation: true)
        let media = loader(server)
        let task = Task { try await media.data(for: url("a"), maxBytes: 100) }
        await eventually { await server.requested.count == 1 }
        await media.purge()
        await #expect(throws: CancellationError.self) { try await task.value }
        await eventually { await server.cancelled == [url("a")] }
        await server.answer(url("a"))
        await settle()
        let again = Task { try await media.data(for: url("a"), maxBytes: 100) }
        await eventually { await server.requested.count == 2 }
        await server.answer(url("a"))
        _ = try await again.value
    }

    @Test func purgeForgetsCachedMedia() async throws {
        let server = FakeServer()
        let media = loader(server)
        for attempt in 1...2 {
            let task = Task { try await media.data(for: url("a"), maxBytes: 100) }
            await eventually { await server.requested.count == attempt }
            await server.answer(url("a"))
            _ = try await task.value
            await media.purge()
        }
    }
}
