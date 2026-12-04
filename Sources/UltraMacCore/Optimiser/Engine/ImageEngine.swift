import Foundation

// The engine contract. An engine performs one or more `Step`s on one file.
// Engines never touch the original; the pipeline owns the temp files and the final replace.

public struct EngineError: Error, Equatable, CustomStringConvertible, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var description: String { message }
}

public protocol ImageEngine: Sendable {
    /// Stable identifier written into the ledger, e.g. `apple-imageio` or `pngquant`.
    var id: String { get }
    /// Human-readable name for the Engines panel.
    var displayName: String { get }
    /// False when the engine is not installed or not usable right now (for external tools).
    var isAvailable: Bool { get }
    /// True when this engine can perform `step` on an input of `kind`.
    func canPerform(_ step: Step, on kind: ImageKind) -> Bool
    /// Reads `input`, performs `step`, writes the result to `output`. Must not modify `input`.
    /// Throws `EngineError` with a readable message on failure.
    func perform(_ step: Step, input: URL, output: URL) throws
}
