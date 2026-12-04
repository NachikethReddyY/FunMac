import AppKit
import SwiftUI

/// Owns the line: the folder watcher, the panel, the flights, the sectors, and the
/// pointer tracking that lets clicks through the gaps between cards. What hangs is
/// saved after every change, so it survives relaunches and rebuilds.
@MainActor
final class ClotheslineController {
    static let soundKey = "funmac.clothesline.sound"
    static let showOnHangKey = "funmac.clothesline.showOnHang"

    let model = ClotheslineModel()
    /// Opens a screenshot from the line in the editor. Set by the Screenshots module.
    var onOpenInEditor: ((URL) -> Void)?
    /// Copies the text and codes of a screenshot on the line. Set by the Screenshots module.
    var onCopyText: ((URL) -> Void)?
    /// Opens a screenshot from the line in the style editor. Set by the Screenshots module.
    var onStyle: ((URL) -> Void)?

    private var watcher: ClotheslineWatcher?
    private var panel: ClotheslinePanel?
    private let sectors = ClotheslineSectorsController()
    private var pointerMonitors: [Any] = []
    private var dragWatch: Timer?
    private var draggedID: UUID?
    private var shake = ShakeDetector()
    private var flights: [ClotheslineFlight] = []
    private(set) var isShowing = false
    private let storeURL = LineStore.defaultURL()

    init() {
        model.onChange = { [weak self] in self?.persist() }
    }

    // MARK: Persistence and logging

    private func persist() {
        do {
            try LineStore.save(model.entries, to: storeURL)
        } catch {
            log("could not save the line: \(error.localizedDescription)")
        }
    }

    /// Writes a line to ~/Library/Logs/FunMac/clothesline.log, for finding what went wrong.
    func log(_ message: String) {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/FunMac", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("clothesline.log")
        let stamp = ISO8601DateFormatter().string(from: Date())
        let line = Data("\(stamp) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(line)
            try? handle.close()
        } else {
            try? line.write(to: url)
        }
    }

    // MARK: Card menu

    /// A card was clicked: open its menu below it.
    func selectCard(_ id: UUID) {
        guard let panel, let index = model.displayed.firstIndex(where: { $0.id == id }) else { return }
        let rect = cardScreenRects(in: panel.frame)[index]
        // After the click is handled, since the menu takes over until it closes.
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                CardMenu.popUp(below: rect) { [weak self] item in self?.perform(item, on: id) }
            }
        }
    }

    private func perform(_ item: CardMenuItem, on id: UUID) {
        guard let entry = model.entries.first(where: { $0.id == id }) else { return }
        switch item {
        case .openInEditor:
            onOpenInEditor?(entry.url)
        case .copy:
            model.copy(id)
        case .copyText:
            onCopyText?(entry.url)
        case .style:
            onStyle?(entry.url)
        case .showInFinder:
            NSWorkspace.shared.activateFileViewerSelecting([entry.url])
        case .archive:
            _ = apply(.box, to: entry)
        case .delete:
            _ = apply(.dustbin, to: entry)
        }
    }

    /// Deletes (to the Trash) or archives (to Keepsakes) the card's file, then takes
    /// the card down. The card stays if the file cannot be moved, and the user is told why.
    @discardableResult
    private func apply(_ sector: ClotheslineSector, to entry: LineQueue.Entry) -> Bool {
        let exists = FileManager.default.fileExists(atPath: entry.url.path)
        do {
            if exists {
                switch sector {
                case .dustbin:
                    try FileManager.default.trashItem(at: entry.url, resultingItemURL: nil)
                case .box:
                    try KeepsakeBox.put(entry.url, into: ScreenshotSettings.saveFolder())
                }
            }
            model.takeDown(entry.id)
            log("\(sector.title): \(entry.url.lastPathComponent) \(exists ? "moved" : "was already gone")")
            return true
        } catch {
            log("\(sector.title) failed for \(entry.url.lastPathComponent): \(error.localizedDescription)")
            reportFileError("The screenshot could not be \(sector == .dustbin ? "moved to the Trash" : "archived").", error)
            return false
        }
    }

    private func reportFileError(_ message: String, _ error: Error) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Screenshot"
        alert.informativeText = "\(message)\n\(error.localizedDescription)"
        alert.runModal()
    }

    /// The editor saved changes to this file: the card shows them.
    func refreshed(_ url: URL) {
        model.reloadThumbnail(url)
    }

    // MARK: Watching and hanging

    /// Restores the saved line, then starts watching the screenshot folder. Anything
    /// saved there after this point hangs on the line.
    func start() {
        guard watcher == nil else { return }
        model.restore(LineStore.load(from: storeURL))
        let watcher = ClotheslineWatcher(
            folder: ScreenshotSettings.saveFolder(),
            onNew: { url in Task { @MainActor [weak self] in self?.hang(url) } },
            onChange: {}
        )
        watcher.start()
        self.watcher = watcher
    }

    func stop() {
        watcher?.stop()
        watcher = nil
        hide()
    }

    /// Watches the save folder again, after the user chooses a different one.
    func restartWatcher() {
        guard watcher != nil else { return }
        stop()
        start()
    }

    /// A hung file was renamed in place. The card keeps its place and picture.
    func renamed(from old: URL, to new: URL) {
        model.renamed(from: old, to: new)
    }

    /// Hangs a capture from its image in memory, so it appears at once. Its file
    /// may still be on its way to disk.
    func hangCapture(_ url: URL, image: CGImage, from origin: CGRect?) {
        guard let thumb = ClotheslineThumbnail.make(cgImage: image),
              let entry = model.hang(url, thumbnail: thumb) else { return }
        announce(entry, from: origin)
    }

    /// Hangs a file. `origin` is where the capture was taken, in AppKit screen
    /// coordinates, and the card flies from there. A file already on the line
    /// is ignored, so the watcher and direct calls never duplicate it.
    func hang(_ url: URL, from origin: CGRect? = nil) {
        guard let entry = model.hang(url) else { return }
        announce(entry, from: origin)
    }

    /// The sound, the line coming down, and the flight, once a card has hung.
    private func announce(_ entry: LineQueue.Entry, from origin: CGRect?) {
        if UserDefaults.standard.object(forKey: Self.soundKey) as? Bool ?? true {
            NSSound(named: "Pop")?.play()
        }
        guard UserDefaults.standard.object(forKey: Self.showOnHangKey) as? Bool ?? true else {
            model.landed(entry.id)
            return
        }
        show()
        fly(entry, from: origin)
    }

    func toggle() {
        isShowing ? hide() : show()
    }

    /// A capture is starting: the line comes down, so the new screenshot hangs on a fresh line.
    func dismissForCapture() {
        hide()
    }

    func show() {
        guard let screen = Self.screenUnderPointer() else { return }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let target = ClotheslinePanel.frame(for: screen)
        model.setCapacity(ClotheslineLayout.capacity(forWidth: target.width))
        if !isShowing {
            // Slides down from above the screen, as the line comes into view.
            panel.setFrame(target.offsetBy(dx: 0, dy: ClotheslinePanel.height), display: false)
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.4
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(target, display: true)
            }
            model.breeze()
        } else {
            panel.setFrame(target, display: true)
        }
        isShowing = true
        startPointerTracking()
    }

    func hide() {
        panel?.orderOut(nil)
        sectors.hide()
        isShowing = false
        stopPointerTracking()
    }

    private func makePanel() -> ClotheslinePanel {
        let view = ClotheslineView(model: model, onSelect: { [weak self] id in
            self?.selectCard(id)
        }, onDragBegan: { [weak self] entry in
            self?.dragBegan(entry)
        })
        return ClotheslinePanel(content: NSHostingView(rootView: view))
    }

    // MARK: Dragging a card to a sector

    /// A card was picked up. The sectors stay hidden until the pointer is shaken hard.
    /// The drag is watched on a timer in the common run-loop modes, so it keeps running
    /// while the drag is in progress, until the mouse button comes up.
    private func dragBegan(_ entry: LineQueue.Entry) {
        model.markDragging(entry.id)
        draggedID = entry.id
        shake.reset()
        dragWatch?.invalidate()
        let timer = Timer(timeInterval: 0.03, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tickDrag() }
        }
        RunLoop.main.add(timer, forMode: .common)
        dragWatch = timer
        log("drag began: \(entry.url.lastPathComponent)")
    }

    private func tickDrag() {
        let mouse = NSEvent.mouseLocation
        guard NSEvent.pressedMouseButtons != 0 else {
            endDrag(at: mouse)
            return
        }
        if shake.add(x: mouse.x, at: ProcessInfo.processInfo.systemUptime), !sectors.isShowing,
           let screen = Self.screenUnderPointer() {
            sectors.show(on: screen)
            log("shake: sectors shown")
        }
        if sectors.isShowing {
            sectors.setHovered(sectors.sector(at: mouse))
        }
    }

    /// The mouse is up. If the pointer is in a sector, the card goes there.
    private func endDrag(at mouse: CGPoint) {
        dragWatch?.invalidate()
        dragWatch = nil
        let target = sectors.sector(at: mouse)
        let id = draggedID
        draggedID = nil
        model.endDragging()
        log("drag ended at \(Int(mouse.x)),\(Int(mouse.y)); sector: \(target?.title ?? "none")")
        sectors.hideNow()

        guard let target, let id, let entry = model.entries.first(where: { $0.id == id }) else { return }
        finishSector(entry, target)
    }

    /// The card is removed at once, with no flight, and the sector flashes its word
    /// for a moment before it disappears. The line itself stays where it is.
    private func finishSector(_ entry: LineQueue.Entry, _ sector: ClotheslineSector) {
        guard apply(sector, to: entry) else { return }
        sectors.landed(sector)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            self?.sectors.hideNow()
        }
    }

    static func screenUnderPointer() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
    }

    /// Starts the flight of a new card from the capture to its clothespin. Cards
    /// with no known origin drop in from the top centre of the screen.
    private func fly(_ entry: LineQueue.Entry, from origin: CGRect?) {
        guard let panel, let screen = Self.screenUnderPointer(),
              let index = model.displayed.firstIndex(where: { $0.id == entry.id }),
              let image = model.thumbnails[entry.id]?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            model.landed(entry.id)
            return
        }
        let center = ClotheslineLayout.cardCenter(index: index, width: panel.frame.width)
        let target = CGPoint(x: panel.frame.minX + center.x, y: panel.frame.maxY - center.y)
        let from = origin ?? CGRect(x: screen.frame.midX - 20, y: screen.frame.maxY - 30, width: 40, height: 30)
        let tilt = CGFloat.random(in: -3...3)
        model.markFlying(entry.id)
        let flight = ClotheslineFlight(image: image, from: from, to: target, on: screen, tiltDegrees: tilt)
        flights.append(flight)
        flight.fly { [weak self, weak flight] in
            guard let self else { return }
            self.model.landed(entry.id)
            self.flights.removeAll { $0 === flight }
        }
    }

    // MARK: Click-through

    private func startPointerTracking() {
        guard pointerMonitors.isEmpty else { return }
        let moves = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            Task { @MainActor in self?.updateClickThrough() }
        }
        let localMoves = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            Task { @MainActor in self?.updateClickThrough() }
            return event
        }
        // A click anywhere outside the line takes it down again.
        let clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.hideIfClickedOutside() }
        }
        pointerMonitors = [moves, localMoves, clicks].compactMap { $0 }
        updateClickThrough()
    }

    /// Hides the line when a click lands outside it.
    /// Clicks on the line's cards are inside it, so they never hide it.
    private func hideIfClickedOutside() {
        guard isShowing, let panel else { return }
        let mouse = NSEvent.mouseLocation
        if panel.frame.contains(mouse) { return }
        hide()
    }

    private func stopPointerTracking() {
        pointerMonitors.forEach { NSEvent.removeMonitor($0) }
        pointerMonitors = []
    }

    /// The panel takes clicks only while the pointer is over a card.
    private func updateClickThrough() {
        guard let panel, isShowing else { return }
        let mouse = NSEvent.mouseLocation
        let overCard = cardScreenRects(in: panel.frame).contains { $0.contains(mouse) }
        panel.ignoresMouseEvents = !overCard
    }

    /// A rect in the line's top-left-origin coordinates, converted to screen coordinates.
    static func screenRect(_ rect: CGRect, in panelFrame: CGRect) -> CGRect {
        CGRect(
            x: panelFrame.minX + rect.minX,
            y: panelFrame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    /// Where each card is on screen, from the same geometry the view draws with.
    func cardScreenRects(in panelFrame: CGRect) -> [CGRect] {
        let size = ClotheslineLayout.photoSize
        return model.displayed.indices.map { index in
            let center = ClotheslineLayout.cardCenter(index: index, width: panelFrame.width)
            return CGRect(
                x: panelFrame.minX + center.x - ClotheslineLayout.cardWidth / 2,
                y: panelFrame.maxY - center.y - size.height / 2 - 6,
                width: ClotheslineLayout.cardWidth,
                height: size.height + 12
            )
        }
    }
}
