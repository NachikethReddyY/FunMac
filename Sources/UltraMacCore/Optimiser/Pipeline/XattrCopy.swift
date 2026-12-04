import Darwin
import Foundation

/// Carries a file's extended attributes over to its replacement, so a screenshot stays a screenshot,
/// a download keeps where it came from, and Spotlight keeps the description.
public enum XattrCopy {
    /// Copies every extended attribute of `source` to `destination`, except the optimised marker,
    /// which the pipeline sets itself. Best effort: an attribute macOS refuses to read or write
    /// (some are reserved) is left out and the rest are still copied.
    public static func copyAll(from source: URL, to destination: URL) {
        for name in names(of: source) where name != FileFactsReader.optimisedMarker {
            guard let value = value(of: name, at: source) else { continue }
            destination.withUnsafeFileSystemRepresentation { path in
                guard let path else { return }
                _ = value.withUnsafeBytes { setxattr(path, name, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW) }
            }
        }
    }

    static func names(of url: URL) -> [String] {
        url.withUnsafeFileSystemRepresentation { path -> [String] in
            guard let path else { return [] }
            let size = listxattr(path, nil, 0, XATTR_NOFOLLOW)
            guard size > 0 else { return [] }
            var buffer = [UInt8](repeating: 0, count: size)
            let read = buffer.withUnsafeMutableBytes {
                listxattr(path, $0.baseAddress?.assumingMemoryBound(to: CChar.self), size, XATTR_NOFOLLOW)
            }
            guard read > 0 else { return [] }
            // The list is a run of NUL-terminated names.
            return buffer.prefix(read).split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
        }
    }

    static func value(of name: String, at url: URL) -> Data? {
        url.withUnsafeFileSystemRepresentation { path -> Data? in
            guard let path else { return nil }
            let size = getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW)
            guard size >= 0 else { return nil }
            guard size > 0 else { return Data() }
            var data = Data(count: size)
            let read = data.withUnsafeMutableBytes { getxattr(path, name, $0.baseAddress, size, 0, XATTR_NOFOLLOW) }
            return read == size ? data : nil
        }
    }
}
