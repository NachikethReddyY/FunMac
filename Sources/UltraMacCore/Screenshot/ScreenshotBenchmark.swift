import AppKit
import Foundation

/// Times the screenshot pipeline stage by stage, on this Mac, with the real
/// capture, encoder, text recognition, and on-device model.
///
/// Each run captures the full screen, writes it under a temporary name, reads
/// its text, asks for a title, and renames it. Nothing is added to the line or
/// to your screenshot folder: the files live in a temporary folder that is
/// removed afterwards.
@MainActor
public enum ScreenshotBenchmark {
    public struct Run: Equatable, Sendable {
        public var capture: Double
        public var encode: Double
        public var writeTemporary: Double
        public var textRecognition: Double
        public var summary: Double?
        public var rename: Double
        /// From the start of the capture until the temporary file is on disk.
        public var untilVisible: Double
        /// From the start of the capture until the final name is in place.
        public var untilNamed: Double
        /// Wall-clock time the run started and ended.
        public var startedAt: Date
        public var endedAt: Date
    }

    /// Ten runs with idle gaps before each, so some start warm and some after
    /// the on-device model and Vision have had time to unload.
    public static let seriesGaps: [Double] = [0, 0, 2, 5, 10, 20, 30, 60, 120, 180]

    public static let logURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/FunMac/benchmark.txt")

    /// Runs the pipeline once per entry of `gaps`, waiting that many seconds
    /// before each run. Returns a report and writes it to `logURL`.
    public static func run(gaps: [Double] = [0, 0, 0]) async -> String {
        guard ScreenCapturer.hasPermission else {
            return "Screen Recording permission is not granted, so the benchmark cannot capture the screen."
        }
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            return "No screen found."
        }
        var samples: [Run] = []
        var notes: [String] = []
        for (index, gap) in gaps.enumerated() {
            if gap > 0 { try? await Task.sleep(for: .seconds(gap)) }
            do {
                samples.append(try await measure(on: screen))
            } catch {
                notes.append("Run \(index + 1) failed: \(error.localizedDescription)")
            }
        }
        let report = format(samples, gaps: gaps, notes: notes)
        try? FileManager.default.createDirectory(at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? report.write(to: logURL, atomically: true, encoding: .utf8)
        return report
    }

    /// A picture with known text, so the text and title steps do the same work every run.
    static func sampleTextImage() -> CGImage? {
        let width = 1200, height = 500
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let graphics = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        let text = "Quarterly Budget Review\nNet income 33,300 dollars\nRevenue grew 12 percent this quarter"
        (text as NSString).draw(
            in: CGRect(x: 60, y: 60, width: width - 120, height: height - 120),
            withAttributes: [.font: NSFont.systemFont(ofSize: 56), .foregroundColor: NSColor.black]
        )
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    /// One pass through the pipeline. Capture and the card's thumbnail are timed
    /// on the real screen; the file write, text recognition, title and rename run
    /// on the real capture and the fixed test picture respectively.
    private static func measure(on screen: NSScreen) async throws -> Run {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("UltraMacBenchmark-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        guard let sample = sampleTextImage() else { throw ScreenCapturer.CaptureError.pixelReadFailed }

        // In the app the model loads while the user is selecting, so it is warm by the time text is ready.
        LocalSummarizer.prewarm()

        let startedAt = Date()
        let start = now()
        let image = try await ScreenCapturer.captureFullScreen(screen)
        let captured = now()

        _ = ClotheslineThumbnail.make(cgImage: image)
        let visible = now()

        guard let data = ImageEncoder.encode(image, as: .png) else { throw ScreenCapturer.CaptureError.pixelReadFailed }
        let encoded = now()

        let temporary = folder.appendingPathComponent(".pending.png")
        try data.write(to: temporary, options: .atomic)
        let written = now()

        let lines = (try? await TextRecognizer.lines(in: sample)) ?? []
        let recognized = now()

        let text = lines.map(\.text).joined(separator: "\n")
        var summary: Double?
        var titled: String?
        if LocalModelStatus.current == .available, !text.isEmpty {
            let summaryStart = now()
            titled = try? await LocalSummarizer.summarize(text)
            summary = now() - summaryStart
        }
        let summarized = now()

        let name = ScreenshotNaming.fileName(date: Date(), appName: "Benchmark", summary: titled, fileExtension: "png")
        let final = folder.appendingPathComponent(name)
        try FileManager.default.moveItem(at: temporary, to: final)
        let named = now()

        return Run(
            capture: captured - start,
            encode: encoded - visible,
            writeTemporary: written - encoded,
            textRecognition: recognized - written,
            summary: summary,
            rename: named - summarized,
            untilVisible: visible - start,
            untilNamed: named - start,
            startedAt: startedAt,
            endedAt: Date()
        )
    }

    private static func now() -> Double {
        Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000
    }

    /// Median of the values, in milliseconds.
    static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        let middle = sorted.count / 2
        return sorted.count % 2 == 0 ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    public static func format(_ runs: [Run], gaps: [Double] = [], notes: [String] = []) -> String {
        guard !runs.isEmpty else { return (["No run completed."] + notes).joined(separator: "\n") }
        func line(_ label: String, _ values: [Double]) -> String {
            let ms = values.map { $0 * 1000 }
            let padded = label.padding(toLength: 22, withPad: " ", startingAt: 0)
            return "\(padded) median \(String(format: "%7.1f", median(ms))) ms   min \(String(format: "%7.1f", ms.min() ?? 0))   max \(String(format: "%7.1f", ms.max() ?? 0))"
        }
        var lines = ["Ultra Mac screenshot pipeline benchmark, \(runs.count) run(s)",
                     "Model: \(LocalModelStatus.current.message)",
                     ""]
        lines.append(line("Capture (full screen)", runs.map(\.capture)))
        lines.append(line("Card thumbnail", runs.map { $0.untilVisible - $0.capture }))
        lines.append(line("Encode PNG", runs.map(\.encode)))
        lines.append(line("Write file", runs.map(\.writeTemporary)))
        lines.append(line("Text recognition", runs.map(\.textRecognition)))
        let summaries = runs.compactMap(\.summary)
        lines.append(summaries.isEmpty ? "On-device title          not run (model unavailable)" : line("On-device title", summaries))
        lines.append(line("Rename to final name", runs.map(\.rename)))
        lines.append("")
        lines.append(line("Until card on line", runs.map(\.untilVisible)))
        lines.append(line("Until final name", runs.map(\.untilNamed)))
        lines.append("Text and title run on a fixed test picture so every run does the same work.")
        lines.append("")
        lines.append("Per run (gap = idle time before the run; times in ms; card = until card on line)")
        lines.append("run  gap     started     ended       card   ocr   title  named  total")
        let clock = DateFormatter()
        clock.dateFormat = "HH:mm:ss.SSS"
        for (index, run) in runs.enumerated() {
            let gap = index < gaps.count ? gaps[index] : 0
            let title = run.summary.map { String(format: "%5.0f", $0 * 1000) } ?? "  n/a"
            lines.append(String(format: "%3d  %5.0fs  %@  %@  %5.0f  %5.0f  %@  %5.0f  %5.0f",
                                index + 1, gap,
                                clock.string(from: run.startedAt), clock.string(from: run.endedAt),
                                run.untilVisible * 1000, run.textRecognition * 1000, title,
                                run.rename * 1000, run.untilNamed * 1000))
        }
        lines += notes
        return lines.joined(separator: "\n")
    }
}
