import CoreGraphics
import Foundation

/// Puts recognised lines into reading order and turns an `OCRResult` into the
/// string that gets copied. Pure, so it is tested without Vision.
enum OCRText {
    /// Top to bottom, then left to right within a row.
    ///
    /// Vision boxes have a bottom-left origin, so a higher `maxY` is higher on
    /// the screen. Lines whose vertical centres are less than half the median
    /// line height apart count as one row. This keeps a row's words together
    /// even when Vision returns them out of order or a little uneven.
    static func readingOrder(_ lines: [TextLine]) -> [TextLine] {
        guard lines.count > 1 else { return lines }
        let tolerance = medianHeight(of: lines) / 2

        let topFirst = lines.sorted { a, b in
            if a.box.maxY != b.box.maxY { return a.box.maxY > b.box.maxY }
            return a.box.minX < b.box.minX
        }

        var rows: [[TextLine]] = []
        for line in topFirst {
            if let row = rows.last, let anchor = row.first,
               abs(line.box.midY - anchor.box.midY) < tolerance {
                rows[rows.count - 1].append(line)
            } else {
                rows.append([line])
            }
        }
        return rows.flatMap { row in row.sorted { $0.box.minX < $1.box.minX } }
    }

    /// The copied string. The lines in reading order, one per line. When there
    /// are codes, they follow after a blank line, one per line. A screen with a
    /// single code and no text copies just the code, so scanning a QR code copies
    /// its link.
    static func text(_ result: OCRResult) -> String {
        let body = readingOrder(result.lines).map(\.text).joined(separator: "\n")
        guard !result.codes.isEmpty else { return body }

        let codes = result.codes.joined(separator: "\n")
        let hasText = !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasText ? body + "\n\n" + codes : codes
    }

    private static func medianHeight(of lines: [TextLine]) -> CGFloat {
        let heights = lines.map { $0.box.height }.sorted()
        let middle = heights.count / 2
        if heights.count.isMultiple(of: 2) {
            return (heights[middle - 1] + heights[middle]) / 2
        }
        return heights[middle]
    }
}
