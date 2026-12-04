import Foundation

/// Picks the engine for each step. Engines are tried in the order given, so put the
/// preferred (for example, an installed external tool) first and the Apple engine last.
public struct EngineRouter: Sendable {
    public let engines: [any ImageEngine]

    public init(engines: [any ImageEngine]) {
        self.engines = engines
    }

    public func engine(for step: Step, on kind: ImageKind) -> (any ImageEngine)? {
        engines.first { $0.isAvailable && $0.canPerform(step, on: kind) }
    }
}
