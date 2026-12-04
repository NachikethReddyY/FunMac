import AppKit
import Testing
@testable import UltraMacCore

@MainActor
struct GIFPasterTests {
    private let gif = Data("GIF89a-one".utf8)
    private let other = Data("GIF87a-two".utf8)

    /// A private pasteboard and folder, and a record of what the paster did.
    @MainActor
    private final class Rig {
        let pasteboard = NSPasteboard(name: .init("gif-paster-tests-\(UUID().uuidString)"))
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("gif-paster-tests-\(UUID().uuidString)", isDirectory: true)
        var presses = 0
        var trustRequests = 0
        /// What was on the pasteboard at the moment of each ⌘V.
        var pressedTypes: [[String]] = []

        func paster(trusted: Bool = true, delay: Duration = .milliseconds(30)) -> SystemGIFPaster {
            SystemGIFPaster(
                pasteboard: pasteboard, directory: directory,
                trusted: { trusted },
                requestTrust: { self.trustRequests += 1 },
                pressPaste: {
                    self.presses += 1
                    self.pressedTypes.append(self.types)
                },
                restoreDelay: delay
            )
        }

        var types: [String] { (pasteboard.pasteboardItems?.first?.types ?? []).map(\.rawValue) }
        var string: String? { pasteboard.string(forType: .string) }
        var gif: Data? { pasteboard.data(forType: .init(SystemGIFPaster.gifType)) }
        var files: [String] { (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [] }

        func put(_ text: String) {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
        }

        func tearDown() {
            pasteboard.releaseGlobally()
            try? FileManager.default.removeItem(at: directory)
        }
    }

    @Test func recognisesGIFHeaders() {
        #expect(SystemGIFPaster.isGIF(gif))
        #expect(SystemGIFPaster.isGIF(other))
        #expect(SystemGIFPaster.isGIF(Data("xxGIF89a".utf8).dropFirst(2)))
        #expect(!SystemGIFPaster.isGIF(Data("GIF8".utf8)))
        #expect(!SystemGIFPaster.isGIF(Data("\u{89}PNG\r\n".utf8)))
    }

    @Test func fileNamesAreSafe() {
        #expect(SystemGIFPaster.fileName(for: "Happy Cat") == "Happy Cat.gif")
        #expect(SystemGIFPaster.fileName(for: "../..:a/b\u{0}\nc") == "a b c.gif")
        #expect(SystemGIFPaster.fileName(for: ".hidden.GIF") == "hidden.gif")
        #expect(SystemGIFPaster.fileName(for: " /:. ") == "GIF.gif")
        #expect(SystemGIFPaster.fileName(for: "") == "GIF.gif")
        #expect(SystemGIFPaster.fileName(for: String(repeating: "a", count: 200)).count == 60)
        #expect(SystemGIFPaster.fileName(for: String(repeating: "👨‍👩‍👧‍👦", count: 60)).utf8.count <= 200)
    }

    @Test func representationsOfferOnlyGIFAndFile() {
        let file = URL(fileURLWithPath: "/tmp/a b.gif")
        let passing = SystemGIFPaster.representations(gif: gif, fileURL: file, transient: true)
        #expect(passing.map(\.type) == [
            "com.compuserve.gif", "public.file-url", ClipboardPolicy.transientType, ClipboardPolicy.ownWriteType,
        ])
        #expect(passing[1].data == Data(file.absoluteString.utf8))
        let kept = SystemGIFPaster.representations(gif: gif, fileURL: file, transient: false)
        #expect(!kept.map(\.type).contains(ClipboardPolicy.transientType))
    }

    @Test func pasteWritesPressesAndRestores() async {
        let rig = Rig()
        defer { rig.tearDown() }
        rig.put("mine")
        let paster = rig.paster()
        #expect(await paster.paste(gif, named: "Cat") == .pasted)
        #expect(rig.presses == 1)
        #expect(rig.pressedTypes[0].contains(SystemGIFPaster.gifType))
        #expect(rig.pressedTypes[0].contains(ClipboardPolicy.transientType))
        #expect(!rig.pressedTypes[0].contains(PasteboardType.png))
        #expect(!rig.pressedTypes[0].contains(PasteboardType.tiff))
        #expect(!rig.pressedTypes[0].contains(PasteboardType.string))
        #expect(rig.pasteboard.pasteboardItems?.count == 1)
        #expect(rig.files == ["Cat.gif"])
        await paster.pendingRestore?.value
        #expect(rig.string == "mine")
        #expect(rig.types.contains(ClipboardPolicy.ownWriteType))
        #expect(rig.gif == nil)
    }

    @Test func restoreLeavesANewerCopyAlone() async {
        let rig = Rig()
        defer { rig.tearDown() }
        rig.put("mine")
        let paster = rig.paster()
        _ = await paster.paste(gif, named: "Cat")
        rig.put("newer")
        await paster.pendingRestore?.value
        #expect(rig.string == "newer")
    }

    @Test func backToBackPastesKeepTheOriginal() async {
        let rig = Rig()
        defer { rig.tearDown() }
        rig.put("mine")
        let paster = rig.paster(delay: .milliseconds(100))
        _ = await paster.paste(gif, named: "One")
        _ = await paster.paste(other, named: "Two")
        #expect(rig.gif == other)
        #expect(rig.files == ["Two.gif"])
        await paster.pendingRestore?.value
        #expect(rig.string == "mine")
    }

    @Test func pasteAfterANewerCopyRestoresThatCopy() async {
        let rig = Rig()
        defer { rig.tearDown() }
        rig.put("mine")
        let paster = rig.paster(delay: .milliseconds(100))
        _ = await paster.paste(gif, named: "One")
        rig.put("newer")
        _ = await paster.paste(other, named: "Two")
        await paster.pendingRestore?.value
        #expect(rig.string == "newer")
    }

    @Test func untrustedPasteOnlyCopies() async {
        let rig = Rig()
        defer { rig.tearDown() }
        rig.put("mine")
        let paster = rig.paster(trusted: false)
        #expect(await paster.paste(gif, named: "Cat") == .copiedOnly)
        #expect(rig.presses == 0)
        #expect(rig.trustRequests == 1)
        #expect(paster.pendingRestore == nil)
        #expect(rig.gif == gif)
        #expect(!rig.types.contains(ClipboardPolicy.transientType))
        #expect(rig.files == ["Cat.gif"])
    }

    @Test func nonGIFIsRefusedAndNothingIsWritten() async {
        let rig = Rig()
        defer { rig.tearDown() }
        rig.put("mine")
        let before = rig.pasteboard.changeCount
        let paster = rig.paster()
        guard case .refused = await paster.paste(Data("<html>".utf8), named: "x") else {
            Issue.record("Expected a refusal")
            return
        }
        paster.copy(Data("<html>".utf8), named: "x")
        #expect(rig.pasteboard.changeCount == before)
        #expect(rig.presses == 0)
        #expect(rig.files.isEmpty)
    }

    @Test func copyStaysAndSurvivesAPendingRestore() async {
        let rig = Rig()
        defer { rig.tearDown() }
        rig.put("mine")
        let paster = rig.paster()
        _ = await paster.paste(gif, named: "One")
        let restore = paster.pendingRestore
        paster.copy(other, named: "Two")
        await restore?.value
        #expect(rig.gif == other)
        #expect(rig.types.contains(ClipboardPolicy.ownWriteType))
        #expect(!rig.types.contains(ClipboardPolicy.transientType))
        let file = rig.pasteboard.string(forType: .fileURL).flatMap(URL.init(string:))
        #expect(file.flatMap { try? Data(contentsOf: $0) } == other)
        paster.clearTemporaryFiles()
        #expect(rig.files.isEmpty)
    }

    @Test func copyLinkIsAnOrdinaryStringCopy() {
        let rig = Rig()
        defer { rig.tearDown() }
        rig.paster().copyLink(URL(string: "https://media.example/a.gif")!)
        #expect(rig.string == "https://media.example/a.gif")
        #expect(!rig.types.contains(ClipboardPolicy.ownWriteType))
        #expect(!rig.types.contains(ClipboardPolicy.transientType))
    }
}
