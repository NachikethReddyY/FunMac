import Foundation

/// What a clipboard entry holds. Derived from the payload, never stored
/// separately, so the two cannot disagree.
public enum ClipboardItemKind: String, Codable, Sendable {
    case text
    case richText
    case image
    case file
}

/// The content of one clipboard entry. Image bytes live on disk as a PNG;
/// the payload only stores the file name and pixel size.
public enum ClipboardPayload: Codable, Equatable, Sendable {
    case text(String)
    case richText(rtf: Data, plain: String)
    case image(fileName: String, width: Int, height: Int)
    case files([URL])
}

/// One remembered copy.
public struct ClipboardItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var payload: ClipboardPayload
    public var sourceAppBundleID: String?
    public var sourceAppName: String?
    public var createdAt: Date
    public var lastUsedAt: Date
    public var pinned: Bool

    public init(
        id: UUID = UUID(),
        payload: ClipboardPayload,
        sourceAppBundleID: String?,
        sourceAppName: String?,
        createdAt: Date,
        lastUsedAt: Date,
        pinned: Bool = false
    ) {
        self.id = id
        self.payload = payload
        self.sourceAppBundleID = sourceAppBundleID
        self.sourceAppName = sourceAppName
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt
        self.pinned = pinned
    }

    public var kind: ClipboardItemKind {
        switch payload {
        case .text: .text
        case .richText: .richText
        case .image: .image
        case .files: .file
        }
    }

    /// Text the search box matches against: the content, file names for files,
    /// and the source app name.
    public var searchText: String {
        let content: String
        switch payload {
        case .text(let text):
            content = text
        case .richText(_, let plain):
            content = plain
        case .image:
            content = "image"
        case .files(let urls):
            content = urls.map { "\($0.lastPathComponent) \($0.path)" }.joined(separator: "\n")
        }
        return [content, sourceAppName ?? ""].joined(separator: "\n")
    }
}
