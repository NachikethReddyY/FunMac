import Foundation

public enum HidutilError: Error, Equatable {
    /// `hidutil` could not be started.
    case launchFailed(String)
    /// `hidutil` ran and exited with a non-zero status.
    case failed(status: Int32, output: String)
}

/// Runs `hidutil` property commands. A protocol so tests can fake the system.
public protocol HidutilRunning: AnyObject {
    /// Runs `hidutil` with `arguments` and returns its output, or why it failed.
    func run(_ arguments: [String]) -> Result<String, HidutilError>
}

/// Runs `/usr/bin/hidutil` through `Process`. Never prompts and needs no permission.
public final class ProcessHidutilRunner: HidutilRunning {
    public init() {}

    public func run(_ arguments: [String]) -> Result<String, HidutilError> {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            return .failure(.launchFailed(error.localizedDescription))
        }
        // Read before waiting, so a full pipe cannot block the child.
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(decoding: data, as: UTF8.self)
        guard process.terminationStatus == 0 else {
            return .failure(.failed(status: process.terminationStatus, output: output))
        }
        return .success(output)
    }
}
