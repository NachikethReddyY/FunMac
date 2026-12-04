import Foundation
import Testing
@testable import UltraMacCore

@MainActor
struct GIFPanelModelTests {
    @Test func noKeyAsksNothing() async {
        let rig = GIFRig(hasKey: false)
        let model = rig.model()
        model.activate()
        model.query = "cat"
        await settle()
        #expect(model.phase == .noKey)
        #expect(await rig.provider.calls.isEmpty)
    }

    @Test func nothingHappensBeforeActivation() async {
        let rig = GIFRig()
        let model = rig.model()
        model.query = "cat"
        await settle()
        #expect(rig.built == 0)
        #expect(await rig.provider.calls.isEmpty)
    }

    @Test func activatingWithNoQueryAsksForTrendingOnce() async {
        let rig = GIFRig()
        let model = rig.model()
        model.activate()
        model.activate()
        await waitUntil { model.phase == .loaded }
        model.deactivate()
        model.activate()
        await settle()
        #expect(model.phase == .loaded)
        #expect(rig.built == 1)
        #expect(await rig.provider.calls == ["/1"])
    }

    @Test func fastTypingSearchesOnce() async {
        let rig = GIFRig()
        let model = rig.model(debounce: .milliseconds(30))
        model.activate()
        await waitUntil { model.phase == .loaded }
        for text in ["c", "ca", "cat", "cat "] { model.query = text }
        await waitUntil { model.phase == .loaded }
        await settle()
        #expect(await rig.provider.calls == ["/1", "cat/1"])
    }

    @Test func aStaleAnswerIsDroppedAndReturnNeverPastesAnOldResult() async {
        let rig = GIFRig()
        await rig.provider.hold("slow")
        let model = rig.model()
        model.activate()
        await waitUntil { model.phase == .loaded }
        model.query = "slow"
        #expect(model.selected == nil)
        model.perform(.paste)
        #expect(!model.isPreparing)
        await waitUntil { await rig.provider.calls.contains("slow/1") }
        model.query = "fast"
        await waitUntil { model.phase == .loaded }
        await rig.provider.release()
        await settle()
        #expect(model.items.first?.id == "fast-1-0")
    }

    @Test func errorsShowAndRetryAsksAgain() async {
        let rig = GIFRig()
        await rig.provider.fail(with: .offline)
        let model = rig.model()
        model.activate()
        await waitUntil { model.phase == .failed(.offline) }
        model.deactivate()
        model.activate()
        await settle()
        #expect(await rig.provider.calls.count == 1)
        await rig.provider.fail(with: nil)
        model.retry()
        await waitUntil { model.phase == .loaded }
        #expect(await rig.provider.calls.count == 2)
    }

    @Test func noResultsIsEmpty() async {
        let rig = GIFRig()
        await rig.provider.setPageSize(0)
        let model = rig.model()
        model.activate()
        await waitUntil { model.phase == .empty }
        #expect(model.phase == .empty)
    }

    @Test func returnDownloadsTheFullGIFClosesAndPastes() async {
        let rig = GIFRig()
        let model = rig.model()
        model.activate()
        await waitUntil { model.phase == .loaded }
        model.perform(.move(.right))
        model.perform(.paste)
        model.perform(.paste)
        #expect(model.isPreparing)
        // Closing releases and cancels the model, as the panel does.
        rig.onClose = { model.cancel() }
        await waitUntil { !rig.paster.pasted.isEmpty }
        await settle()
        #expect(await rig.media.requests == [URL(string: "https://static.klipy.com/-1-1-full.gif")!])
        #expect(rig.paster.pasted == ["Title 1"])
        #expect(rig.closed == 1)
        #expect(rig.deactivated == 1)
        #expect(rig.reports.isEmpty)
    }

    @Test func escapeWhilePreparingCancelsWithoutClosing() async {
        let rig = GIFRig()
        await rig.media.hold()
        let model = rig.model()
        model.activate()
        await waitUntil { model.phase == .loaded }
        model.perform(.paste)
        await waitUntil { await rig.media.requests.count == 1 }
        #expect(model.perform(.escape))
        #expect(!model.isPreparing)
        #expect(!model.perform(.escape))
        await rig.media.release()
        await settle()
        #expect(rig.closed == 0)
        #expect(rig.paster.pasted.isEmpty)
    }

    @Test func changingTheQueryOrModeCancelsPreparing() async {
        let rig = GIFRig()
        await rig.media.hold()
        let model = rig.model()
        model.activate()
        await waitUntil { model.phase == .loaded }
        model.perform(.paste)
        model.query = "dog"
        #expect(!model.isPreparing)
        await waitUntil { model.phase == .loaded }
        model.perform(.paste)
        model.deactivate()
        #expect(!model.isPreparing)
        await rig.media.release()
        await settle()
        #expect(rig.closed == 0)
    }

    @Test func aFailedDownloadAndARefusalAreSaid() async {
        let rig = GIFRig()
        await rig.media.setStatus(500)
        let model = rig.model()
        model.activate()
        await waitUntil { model.phase == .loaded }
        model.perform(.paste)
        await waitUntil { model.notice != nil }
        #expect(model.notice == "Couldn't download the GIF.")
        #expect(rig.closed == 0)

        await rig.media.setStatus(200)
        rig.paster.outcome = .refused("No.")
        model.perform(.paste)
        await waitUntil { !rig.reports.isEmpty }
        #expect(rig.reports == ["No."])
    }

    @Test func copyingTheGIFDownloadsAndCopyingTheLinkDoesNot() async {
        let rig = GIFRig()
        let model = rig.model()
        model.activate()
        await waitUntil { model.phase == .loaded }
        model.perform(.copyName)
        #expect(rig.paster.links == [URL(string: "https://static.klipy.com/-1-0-full.gif")!])
        #expect(rig.closed == 1)
        #expect(await rig.media.requests.isEmpty)
        model.perform(.copy)
        await waitUntil { rig.closed == 2 }
        #expect(rig.paster.copied == ["Title 0"])
        #expect(rig.paster.pasted.isEmpty)
    }

    @Test func nextPagesLoadOnceWithoutRepeatsUpToTheLimit() async {
        let rig = GIFRig()
        let model = rig.model(maxItems: 25)
        model.activate()
        await waitUntil { model.phase == .loaded }
        #expect(model.items.count == 10)
        model.itemAppeared(at: 0)
        await settle()
        #expect(await rig.provider.calls.count == 1)
        model.itemAppeared(at: 9)
        model.itemAppeared(at: 8)
        await waitUntil { model.items.count > 10 }
        // Each later page repeats one item of the page before it.
        #expect(model.items.count == 19)
        model.itemAppeared(at: 18)
        await waitUntil { model.items.count > 19 }
        #expect(model.items.count == 25)
        #expect(Set(model.items.map(\.id)).count == 25)
        model.itemAppeared(at: 24)
        await settle()
        #expect(await rig.provider.calls == ["/1", "/2", "/3"])
    }

    @Test func aFailedNextPageWaitsForRetry() async {
        let rig = GIFRig()
        let model = rig.model()
        model.activate()
        await waitUntil { model.phase == .loaded }
        await rig.provider.fail(with: .rateLimited)
        model.itemAppeared(at: 9)
        await waitUntil { model.pageFailed }
        model.itemAppeared(at: 9)
        await settle()
        #expect(await rig.provider.calls.count == 2)
        #expect(model.phase == .loaded)
        await rig.provider.fail(with: nil)
        model.retry()
        await waitUntil { model.items.count > 10 }
        #expect(!model.pageFailed)
    }

    private func settle() async {
        try? await Task.sleep(for: .milliseconds(60))
    }

    private func waitUntil(_ condition: @MainActor () async -> Bool) async {
        for _ in 0..<100 {
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Timed out")
    }
}

/// A GIF model with a fake service, network and pasteboard.
@MainActor
final class GIFRig {
    let provider = FakeGIFProvider()
    let media = FakeGIFMedia()
    let paster = FakeGIFPaster()
    let hasKey: Bool
    var built = 0
    var closed = 0
    var deactivated = 0
    var reports: [String] = []
    var onClose: () -> Void = {}

    init(hasKey: Bool = true) { self.hasKey = hasKey }

    func model(debounce: Duration = .zero, maxItems: Int = 150) -> GIFPanelModel {
        GIFPanelModel(
            makeProvider: {
                self.built += 1
                return self.hasKey ? self.provider : nil
            },
            loader: GIFMediaLoader(transport: media.transport, allows: { _ in true }),
            paster: paster,
            close: {
                self.closed += 1
                self.onClose()
            },
            report: { self.reports.append($0) },
            deactivateApp: { self.deactivated += 1 },
            debounce: debounce, pasteDelay: .zero, maxItems: maxItems
        )
    }
}

actor FakeGIFProvider: GIFProviding {
    nonisolated let searchPlaceholder = "Search KLIPY"
    nonisolated let attribution = "Powered by KLIPY"
    /// "query/page", with an empty query for trending.
    private(set) var calls: [String] = []
    private var failure: GIFError?
    private var pageSize = 10
    private var heldQuery: String?
    private var held: CheckedContinuation<Void, Never>?

    func fail(with error: GIFError?) { failure = error }
    func setPageSize(_ size: Int) { pageSize = size }
    func hold(_ query: String) { heldQuery = query }
    func release() { held?.resume(); held = nil }

    func trending(page: Int) async throws -> GIFPage { try await answer("", page) }
    func search(_ query: String, page: Int) async throws -> GIFPage { try await answer(query, page) }
    nonisolated func allowsMedia(_ url: URL) -> Bool { true }

    private func answer(_ query: String, _ page: Int) async throws -> GIFPage {
        calls.append("\(query)/\(page)")
        // Ignores cancellation, so a late answer really arrives.
        if query == heldQuery { await withCheckedContinuation { held = $0 } }
        if let failure { throw failure }
        let items = (0..<pageSize).map { index in
            // The first item of a later page repeats the last of the one before.
            let (from, at) = page > 1 && index == 0 ? (page - 1, pageSize - 1) : (page, index)
            let name = "\(query)-\(from)-\(at)"
            let media = { (kind: String) in
                GIFMedia(url: URL(string: "https://static.klipy.com/\(name)-\(kind).gif")!, width: 10, height: 10)
            }
            return GIFItem(id: name, title: "Title \(at)", thumbnail: media("small"), full: media("full"))
        }
        return GIFPage(items: items, nextPage: page + 1)
    }
}

actor FakeGIFMedia {
    private(set) var requests: [URL] = []
    private var status = 200
    private var holding = false
    private var held: [CheckedContinuation<Void, Never>] = []

    func setStatus(_ value: Int) { status = value }
    func hold() { holding = true }
    func release() {
        holding = false
        held.forEach { $0.resume() }
        held = []
    }

    nonisolated var transport: GIFTransport {
        { request in
            let status = await self.receive(request.url!)
            return (Data("GIF89a".utf8),
                    HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }

    private func receive(_ url: URL) async -> Int {
        requests.append(url)
        if holding { await withCheckedContinuation { held.append($0) } }
        return status
    }
}

@MainActor
final class FakeGIFPaster: GIFPasting {
    var outcome = GIFPasteOutcome.pasted
    var pasted: [String] = []
    var copied: [String] = []
    var links: [URL] = []

    func paste(_ gif: Data, named title: String) async -> GIFPasteOutcome {
        pasted.append(title)
        return outcome
    }

    func copy(_ gif: Data, named title: String) { copied.append(title) }
    func copyLink(_ url: URL) { links.append(url) }
}
