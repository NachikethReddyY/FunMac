import Foundation

/// Recently used bytes, dropping the least recently used to stay under a limit.
struct ByteLRU: Sendable {
    let limit: Int
    private(set) var totalBytes = 0
    private var entries: [URL: Data] = [:]
    /// Least recently used first.
    private var order: [URL] = []

    init(limit: Int) {
        self.limit = limit
    }

    /// An item larger than the whole limit is not kept.
    mutating func insert(_ data: Data, for url: URL) {
        guard data.count <= limit else { return }
        remove(url)
        while totalBytes + data.count > limit, let oldest = order.first {
            remove(oldest)
        }
        entries[url] = data
        order.append(url)
        totalBytes += data.count
    }

    mutating func value(for url: URL) -> Data? {
        guard let data = entries[url] else { return nil }
        order.removeAll { $0 == url }
        order.append(url)
        return data
    }

    private mutating func remove(_ url: URL) {
        guard let old = entries.removeValue(forKey: url) else { return }
        order.removeAll { $0 == url }
        totalBytes -= old.count
    }
}

/// Fetches GIF media and keeps it in memory only.
actor GIFMediaLoader {
    /// Responses arrive whole, so this caps how many are held while loading.
    static let maxConcurrentFetches = 6

    private struct Waiter {
        let maxBytes: Int
        let continuation: CheckedContinuation<Data, any Error>
    }

    /// One fetch, shared by everyone asking for the same URL.
    private struct Flight {
        let id = UUID()
        /// Nil while waiting for a free slot.
        var task: Task<Void, Never>?
        var waiters: [UUID: Waiter] = [:]
    }

    private let transport: GIFTransport
    private let allows: @Sendable (URL) -> Bool
    private var cache: ByteLRU
    private var flights: [URL: Flight] = [:]
    private var queue: [URL] = []
    /// Transport calls that have not returned yet, cancelled ones included.
    private var running = 0

    init(
        transport: @escaping GIFTransport = GIFNetwork.transport,
        allows: @escaping @Sendable (URL) -> Bool,
        cacheLimit: Int = 48 << 20
    ) {
        self.transport = transport
        self.allows = allows
        self.cache = ByteLRU(limit: cacheLimit)
    }

    func data(for url: URL, maxBytes: Int) async throws -> Data {
        try Task.checkCancellation()
        guard allows(url) else { throw GIFError.badResponse }
        if let cached = cache.value(for: url) {
            guard cached.count <= maxBytes else { throw GIFError.badResponse }
            return cached
        }
        let waiter = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                if flights[url] == nil {
                    flights[url] = Flight()
                    queue.append(url)
                }
                flights[url]?.waiters[waiter] = Waiter(maxBytes: maxBytes, continuation: continuation)
                startQueued()
            }
        } onCancel: {
            Task { await self.abandon(waiter, of: url) }
        }
    }

    /// Forgets all media and stops every fetch.
    func purge() {
        cache = ByteLRU(limit: cache.limit)
        let dropped = flights.values
        flights = [:]
        queue = []
        for flight in dropped {
            flight.task?.cancel()
            for waiter in flight.waiters.values {
                waiter.continuation.resume(throwing: CancellationError())
            }
        }
    }

    private func startQueued() {
        while running < Self.maxConcurrentFetches, !queue.isEmpty {
            let url = queue.removeFirst()
            guard let id = flights[url]?.id else { continue }
            running += 1
            flights[url]?.task = Task {
                let result: Result<Data, any Error>
                do {
                    result = .success(try await fetch(url))
                } catch {
                    result = .failure(error)
                }
                finish(url, flight: id, with: result)
            }
        }
    }

    private func fetch(_ url: URL) async throws -> Data {
        try Task.checkCancellation()
        let (data, response) = try await transport(URLRequest(url: url))
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw GIFError.badResponse }
        guard (200..<300).contains(status) else {
            throw status == 429 ? GIFError.rateLimited : GIFError.server(status)
        }
        return data
    }

    private func finish(_ url: URL, flight id: UUID, with result: Result<Data, any Error>) {
        running -= 1
        defer { startQueued() }
        // A purged or abandoned fetch that returns late is thrown away.
        guard let flight = flights[url], flight.id == id else { return }
        flights[url] = nil
        let waiters = flight.waiters.values
        switch result {
        case .success(let data):
            // Kept only if at least one caller finds it an acceptable size.
            if waiters.contains(where: { data.count <= $0.maxBytes }) {
                cache.insert(data, for: url)
            }
            for waiter in waiters {
                if data.count <= waiter.maxBytes {
                    waiter.continuation.resume(returning: data)
                } else {
                    waiter.continuation.resume(throwing: GIFError.badResponse)
                }
            }
        case .failure(let error):
            for waiter in waiters { waiter.continuation.resume(throwing: error) }
        }
    }

    private func abandon(_ waiter: UUID, of url: URL) {
        guard let removed = flights[url]?.waiters.removeValue(forKey: waiter) else { return }
        removed.continuation.resume(throwing: CancellationError())
        guard let flight = flights[url], flight.waiters.isEmpty else { return }
        flight.task?.cancel()
        flights[url] = nil
        queue.removeAll { $0 == url }
    }
}
