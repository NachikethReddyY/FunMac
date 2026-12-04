import Foundation

/// Selection in a grid whose sections each begin on a new visual row.
public struct EmojiGridSelection: Equatable, Sendable {
    public enum Direction: Equatable, Sendable { case left, right, up, down }

    public private(set) var index: Int = 0
    private var sectionCounts: [Int]
    private var columns: Int
    private var rows: [Range<Int>] {
        var result: [Range<Int>] = []
        var start = 0
        for count in sectionCounts {
            let safeCount = max(0, count)
            var offset = 0
            while offset < safeCount {
                let length = min(columns, safeCount - offset)
                result.append((start + offset)..<(start + offset + length))
                offset += length
            }
            start += safeCount
        }
        return result
    }

    public init(sectionCounts: [Int], columns: Int) {
        self.sectionCounts = sectionCounts.map { max(0, $0) }
        self.columns = max(1, columns)
    }

    public mutating func move(_ direction: Direction) {
        let total = sectionCounts.reduce(0, +)
        guard total > 0 else { index = 0; return }
        switch direction {
        case .left: index = max(0, index - 1)
        case .right: index = min(total - 1, index + 1)
        case .up, .down:
            let rowList = rows
            guard let current = rowList.firstIndex(where: { $0.contains(index) }) else { return }
            let target = direction == .up ? current - 1 : current + 1
            guard rowList.indices.contains(target) else { return }
            let column = index - rowList[current].lowerBound
            index = min(rowList[target].lowerBound + column, rowList[target].upperBound - 1)
        }
    }

    public mutating func select(index newIndex: Int) {
        let total = sectionCounts.reduce(0, +)
        index = total == 0 ? 0 : min(max(0, newIndex), total - 1)
    }

    public mutating func relayout(sectionCounts: [Int], columns: Int) {
        self.sectionCounts = sectionCounts.map { max(0, $0) }
        self.columns = max(1, columns)
        select(index: index)
    }
}
