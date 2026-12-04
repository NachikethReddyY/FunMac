import Foundation

/// The highlighted row in the popup's list. Keeps the index inside the list:
/// with no items the index is 0 and nothing is highlighted. Movement stops at
/// the ends and does not wrap.
public struct ClipboardSelection: Equatable, Sendable {
    public private(set) var index: Int
    public private(set) var count: Int

    public init(count: Int) {
        self.count = max(0, count)
        index = 0
    }

    public var isEmpty: Bool { count == 0 }

    public mutating func moveUp() {
        guard count > 0 else { return }
        index = max(0, index - 1)
    }

    public mutating func moveDown() {
        guard count > 0 else { return }
        index = min(count - 1, index + 1)
    }

    /// Highlights `newIndex`, clamped into the list.
    public mutating func select(index newIndex: Int) {
        guard count > 0 else {
            index = 0
            return
        }
        index = min(max(0, newIndex), count - 1)
    }

    /// Call when the list changes size (for example after a search).
    public mutating func clamp(toCount newCount: Int) {
        count = max(0, newCount)
        index = count == 0 ? 0 : min(index, count - 1)
    }
}
