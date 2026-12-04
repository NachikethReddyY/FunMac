import Foundation

/// Gitignore-style patterns matched against paths relative to the watched folder.
///
/// The matcher is pure: patterns are compiled once in `init(lines:)` and every
/// call to `matches(relativePath:)` only inspects the supplied path.
public struct IgnorePatterns: Sendable {
    private struct Pattern: Sendable {
        let isNegated: Bool
        let isDirectoryOnly: Bool
        /// A pattern containing a slash (or starting with one) is relative to the
        /// folder root. A bare name matches that name at any depth.
        let isRooted: Bool
        let segments: [String]

        func matches(candidate: String) -> Bool {
            let parts = candidate.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
            guard !parts.isEmpty else { return false }
            if isRooted {
                return Self.matches(segments: segments, path: parts)
            }
            guard segments.count == 1, let name = parts.last else { return false }
            return Self.matches(segment: segments[0], value: name)
        }

        /// Matches a glob against a whole relative path. `**` is a whole segment
        /// that crosses directory boundaries; `*` and `?` stay inside a segment.
        private static func matches(segments: [String], path: [String]) -> Bool {
            guard let first = segments.first else { return path.isEmpty }
            if first == "**" {
                let rest = Array(segments.dropFirst())
                if matches(segments: rest, path: path) { return true } // zero directories
                if !path.isEmpty && matches(segments: segments, path: Array(path.dropFirst())) { return true }
                return false
            }
            guard let head = path.first, matches(segment: first, value: head) else { return false }
            return matches(segments: Array(segments.dropFirst()), path: Array(path.dropFirst()))
        }

        /// Matches one path component. A `*` consumes zero or more non-separator
        /// characters and a `?` consumes exactly one.
        private static func matches(segment: String, value: String) -> Bool {
            let pattern = Array(segment)
            let text = Array(value)
            var patternIndex = 0
            var textIndex = 0
            var lastStar: Int?
            var starTextIndex = 0

            while textIndex < text.count {
                if patternIndex < pattern.count,
                   pattern[patternIndex] == "?" || pattern[patternIndex] == text[textIndex] {
                    patternIndex += 1
                    textIndex += 1
                } else if patternIndex < pattern.count, pattern[patternIndex] == "*" {
                    lastStar = patternIndex
                    patternIndex += 1
                    starTextIndex = textIndex
                } else if let star = lastStar {
                    patternIndex = star + 1
                    starTextIndex += 1
                    textIndex = starTextIndex
                } else {
                    return false
                }
            }
            while patternIndex < pattern.count, pattern[patternIndex] == "*" { patternIndex += 1 }
            return patternIndex == pattern.count
        }
    }

    private let patterns: [Pattern]

    public init(lines: [String]) {
        var compiled: [Pattern] = []
        for line in lines {
            var text = line
            while let last = text.last, last.isWhitespace { text.removeLast() }
            guard !text.isEmpty, !text.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            if text.trimmingCharacters(in: .whitespaces).hasPrefix("#") { continue }

            let isNegated = text.hasPrefix("!")
            if isNegated { text.removeFirst() }
            guard !text.isEmpty else { continue }

            let isDirectoryOnly = text.hasSuffix("/")
            if isDirectoryOnly { text.removeLast() }

            let isRooted = text.hasPrefix("/") || text.contains("/")
            if text.hasPrefix("/") { text.removeFirst() }

            let segments = text.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
            guard !segments.isEmpty else { continue }

            compiled.append(Pattern(
                isNegated: isNegated,
                isDirectoryOnly: isDirectoryOnly,
                isRooted: isRooted,
                segments: segments
            ))
        }
        patterns = compiled
    }

    /// `true` when the last matching pattern includes the path. Directory-only
    /// patterns match the path's parent directories, so files underneath them
    /// are ignored too.
    public func matches(relativePath: String) -> Bool {
        let parts = relativePath.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard !parts.isEmpty else { return false }
        let candidates = (1...parts.count).map { parts.prefix($0).joined(separator: "/") }

        var ignored = false
        for pattern in patterns {
            let paths = pattern.isDirectoryOnly ? Array(candidates.dropLast()) : candidates
            if paths.contains(where: { pattern.matches(candidate: $0) }) {
                ignored = !pattern.isNegated
            }
        }
        return ignored
    }
}
