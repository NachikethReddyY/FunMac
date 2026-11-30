import AppKit
import CoreGraphics
import SwiftUI

enum EditorTool: String, CaseIterable, Identifiable {
    case rectangle
    case highlight
    case arrow
    case blur
    case step

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rectangle: "Box"
        case .highlight: "Highlight"
        case .arrow: "Arrow"
        case .blur: "Blur"
        case .step: "Step"
        }
    }

    var symbol: String {
        switch self {
        case .rectangle: "rectangle"
        case .highlight: "highlighter"
        case .arrow: "arrow.up.right"
        case .blur: "eye.slash"
        case .step: "1.circle"
        }
    }
}

/// What the editor's buttons do with the finished image.
struct EditorActions {
    var copy: (CGImage) -> Void
    var save: (CGImage) -> Void
    var pin: (CGImage) -> Void
    var copyText: (CGImage) -> Void
    var close: () -> Void
    /// Done: the rendered image, and whether anything was marked on it.
    var done: (CGImage, Bool) -> Void = { _, _ in }
}

struct CaptureEditorView: View {
    let base: CGImage
    let actions: EditorActions

    @State private var document = AnnotationDocument()
    @State private var tool: EditorTool = .rectangle
    @State private var dragStart: CGPoint?
    @State private var dragCurrent: CGPoint?
    @State private var status: String?

    var body: some View {
        VStack(spacing: 8) {
            toolbar
            GeometryReader { proxy in
                let scale = fitScale(for: proxy.size)
                ZStack(alignment: .topLeading) {
                    Image(decorative: base, scale: 1)
                        .resizable()
                        .frame(width: CGFloat(base.width) * scale, height: CGFloat(base.height) * scale)
                    Canvas { context, _ in
                        for annotation in document.annotations {
                            draw(annotation, scale: scale, in: &context)
                        }
                        if let preview = previewAnnotation(scale: scale) {
                            draw(preview, scale: scale, in: &context)
                        }
                    }
                    .frame(width: CGFloat(base.width) * scale, height: CGFloat(base.height) * scale)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .contentShape(Rectangle())
                .gesture(dragGesture(scale: scale))
            }
            footer
        }
        .padding(12)
        .frame(minWidth: 480, minHeight: 320)
    }

    private var toolbar: some View {
        HStack(spacing: 6) {
            ForEach(EditorTool.allCases) { candidate in
                Button {
                    tool = candidate
                } label: {
                    Label(candidate.title, systemImage: candidate.symbol)
                        .labelStyle(.iconOnly)
                        .frame(width: 26, height: 22)
                }
                .buttonStyle(.bordered)
                .tint(tool == candidate ? .accentColor : nil)
                .help(candidate.title)
            }
            Divider().frame(height: 18)
            Button("Undo") { document.undo() }
                .disabled(!document.canUndo)
            Button("Hide Sensitive") { hideSensitiveText() }
                .help("Find emails, card numbers and API keys with on-device text recognition, and blur them")
            Spacer()
        }
    }

    private var footer: some View {
        HStack {
            if let status {
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Copy Text") { actions.copyText(rendered()) }
            Button("Pin") { actions.pin(rendered()) }
            Button("Save") { actions.save(rendered()) }
            Button("Copy") { actions.copy(rendered()) }
                .keyboardShortcut(.defaultAction)
            Button("Done") {
                actions.done(rendered(), !document.annotations.isEmpty)
                actions.close()
            }
                .keyboardShortcut(.cancelAction)
        }
    }

    private func rendered() -> CGImage {
        AnnotationRenderer.render(base: base, annotations: document.annotations) ?? base
    }

    /// Scale from image pixels to view points, so the image fits the space.
    private func fitScale(for size: CGSize) -> CGFloat {
        guard base.width > 0, base.height > 0, size.width > 0, size.height > 0 else { return 1 }
        return min(size.width / CGFloat(base.width), size.height / CGFloat(base.height))
    }

    private func dragGesture(scale: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragStart == nil { dragStart = value.startLocation }
                dragCurrent = value.location
            }
            .onEnded { value in
                defer {
                    dragStart = nil
                    dragCurrent = nil
                }
                let start = (dragStart ?? value.startLocation)
                commit(from: imagePoint(start, scale: scale), to: imagePoint(value.location, scale: scale))
            }
    }

    private func imagePoint(_ point: CGPoint, scale: CGFloat) -> CGPoint {
        CGPoint(x: point.x / scale, y: point.y / scale)
    }

    private func commit(from start: CGPoint, to end: CGPoint) {
        let rect = CaptureGeometry.rect(from: start, to: end)
        switch tool {
        case .rectangle where CaptureGeometry.isLargeEnough(rect, minimum: 3):
            document.add(.rectangle(rect))
        case .highlight where CaptureGeometry.isLargeEnough(rect, minimum: 3):
            document.add(.highlight(rect))
        case .blur where CaptureGeometry.isLargeEnough(rect, minimum: 3):
            document.add(.blur(rect))
        case .arrow where hypot(end.x - start.x, end.y - start.y) > 4:
            document.add(.arrow(from: start, to: end))
        case .step:
            document.addStep(at: end)
        default:
            break
        }
    }

    /// The shape being dragged, drawn before the mouse is released.
    private func previewAnnotation(scale: CGFloat) -> Annotation? {
        guard let start = dragStart, let current = dragCurrent else { return nil }
        let a = imagePoint(start, scale: scale)
        let b = imagePoint(current, scale: scale)
        let rect = CaptureGeometry.rect(from: a, to: b)
        switch tool {
        case .rectangle: return .rectangle(rect)
        case .highlight: return .highlight(rect)
        case .blur: return .blur(rect)
        case .arrow: return .arrow(from: a, to: b)
        case .step: return nil
        }
    }

    private func hideSensitiveText() {
        status = "Reading text…"
        let image = base
        Task { @MainActor in
            do {
                let lines = try await TextRecognizer.lines(in: image)
                let rects = Redaction.sensitiveRects(in: lines, imageWidth: image.width, imageHeight: image.height)
                for rect in rects {
                    document.add(.blur(rect))
                }
                status = rects.isEmpty ? "No sensitive text found" : "Hid \(rects.count) line(s)"
            } catch {
                status = "Text recognition failed: \(error.localizedDescription)"
            }
        }
    }

    /// Draws one annotation scaled into view points. Blur shows a gray block
    /// here; the saved image has the real pixelated result.
    private func draw(_ annotation: Annotation, scale: CGFloat, in context: inout GraphicsContext) {
        let accent = Color(red: 1, green: 0.23, blue: 0.19)
        switch annotation {
        case .rectangle(let rect):
            context.stroke(Path(scaled(rect, scale)), with: .color(accent), lineWidth: 2)
        case .highlight(let rect):
            context.fill(Path(scaled(rect, scale)), with: .color(.yellow.opacity(0.35)))
        case .blur(let rect):
            context.fill(Path(scaled(rect, scale)), with: .color(.gray.opacity(0.7)))
        case .arrow(let from, let to):
            var line = Path()
            line.move(to: CGPoint(x: from.x * scale, y: from.y * scale))
            line.addLine(to: CGPoint(x: to.x * scale, y: to.y * scale))
            context.stroke(line, with: .color(accent), lineWidth: 2)
            let angle = atan2(to.y - from.y, to.x - from.x)
            let head: CGFloat = 12
            var tip = Path()
            tip.move(to: CGPoint(x: to.x * scale, y: to.y * scale))
            tip.addLine(to: CGPoint(x: (to.x - head * cos(angle - .pi / 7)) * scale, y: (to.y - head * sin(angle - .pi / 7)) * scale))
            tip.addLine(to: CGPoint(x: (to.x - head * cos(angle + .pi / 7)) * scale, y: (to.y - head * sin(angle + .pi / 7)) * scale))
            tip.closeSubpath()
            context.fill(tip, with: .color(accent))
        case .step(let number, let at):
            let radius: CGFloat = 12
            let center = CGPoint(x: at.x * scale, y: at.y * scale)
            let circle = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: circle), with: .color(accent))
            context.draw(Text("\(number)").font(.system(size: 13, weight: .bold)).foregroundColor(.white), at: center)
        }
    }

    private func scaled(_ rect: CGRect, _ scale: CGFloat) -> CGRect {
        CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale)
    }
}

/// Hosts the editor in a resizable window.
@MainActor
final class CaptureEditorController {
    private var panel: NSPanel?

    func show(image: CGImage, actions: EditorActions) {
        close()
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let width = min(1000, max(520, CGFloat(image.width) / scale + 40))
        let height = min(760, max(360, CGFloat(image.height) / scale + 110))
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.title = "Screenshot"
        panel.titlebarAppearsTransparent = true
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.contentView = NSHostingView(rootView: CaptureEditorView(base: image, actions: actions))
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.panel = panel
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
    }
}
