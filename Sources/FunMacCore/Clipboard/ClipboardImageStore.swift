import CryptoKit
import Foundation

/// PNG files for clipboard images, named by a hash of their bytes. Copying
/// the same image twice therefore stores one file.
public struct ClipboardImageStore: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// Writes `data` (already PNG-encoded) and returns the file name. Existing
    /// files with the same name are left alone.
    public func writePNG(_ data: Data) throws -> String {
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let name = digest + ".png"
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = url(forFileName: name)
        if !FileManager.default.fileExists(atPath: url.path) {
            try data.write(to: url, options: .atomic)
        }
        return name
    }

    public func url(forFileName name: String) -> URL {
        directory.appendingPathComponent(name)
    }

    public func data(forFileName name: String) throws -> Data {
        try Data(contentsOf: url(forFileName: name))
    }

    /// Removes the file if present. Missing files are not an error.
    public func delete(fileName: String) {
        try? FileManager.default.removeItem(at: url(forFileName: fileName))
    }
}
