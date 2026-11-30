import Foundation

/// The box on the line's pile: a card put into the box is moved into a
/// Keepsakes folder beside the screenshots, so it leaves the line but is kept.
enum KeepsakeBox {
    static let folderName = "Keepsakes"

    static func folder(in saveFolder: URL) -> URL {
        saveFolder.appendingPathComponent(folderName, isDirectory: true)
    }

    /// Moves `url` into the Keepsakes folder. A name already taken there gets
    /// a number, so nothing is overwritten. Returns where the file now is.
    @discardableResult
    static func put(_ url: URL, into saveFolder: URL) throws -> URL {
        let directory = folder(in: saveFolder)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = uniqueDestination(for: url.lastPathComponent, in: directory)
        try FileManager.default.moveItem(at: url, to: destination)
        return destination
    }

    /// `name.png`, or `name 2.png`, `name 3.png`, and so on, whichever is free.
    static func uniqueDestination(for name: String, in directory: URL) -> URL {
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var candidate = directory.appendingPathComponent(name)
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let numbered = ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)"
            candidate = directory.appendingPathComponent(numbered)
            number += 1
        }
        return candidate
    }
}
