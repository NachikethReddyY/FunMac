import CoreGraphics

/// One mark on a screenshot. Coordinates are image pixels, top-left origin.
public enum Annotation: Equatable, Sendable {
    case rectangle(CGRect)
    case highlight(CGRect)
    case arrow(from: CGPoint, to: CGPoint)
    case blur(CGRect)
    case step(number: Int, at: CGPoint)
}

/// The annotations on one screenshot, with undo. Pure value type.
public struct AnnotationDocument: Equatable, Sendable {
    public private(set) var annotations: [Annotation] = []
    private var history: [[Annotation]] = []

    public init() {}

    public mutating func add(_ annotation: Annotation) {
        history.append(annotations)
        annotations.append(annotation)
    }

    /// Adds a numbered step marker. The number is one more than the highest
    /// existing step, so undo makes the next number reuse the freed one.
    public mutating func addStep(at point: CGPoint) {
        let next = (annotations.compactMap { annotation -> Int? in
            if case .step(let number, _) = annotation { return number }
            return nil
        }.max() ?? 0) + 1
        add(.step(number: next, at: point))
    }

    public mutating func undo() {
        guard let previous = history.popLast() else { return }
        annotations = previous
    }

    public var canUndo: Bool { !history.isEmpty }
}
