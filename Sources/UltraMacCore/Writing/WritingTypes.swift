import AppKit
import Foundation

/// A range in UTF-16 code units, the unit NSString, NSSpellChecker and Accessibility use.
public struct TextSpan: Hashable, Sendable, Codable {
    public var location: Int
    public var length: Int
    public init(location: Int, length: Int) {
        self.location = location
        self.length = length
    }
    public init(_ range: NSRange) {
        self.init(location: range.location, length: range.length)
    }
    public var end: Int { location + length }
    public var nsRange: NSRange { NSRange(location: location, length: length) }
    /// A caret at `offset` is in or touching the span: location...end.
    public func touches(_ offset: Int) -> Bool {
        offset >= location && offset <= end
    }
    /// Shares at least one code unit. Zero-length spans never intersect.
    public func intersects(_ other: TextSpan) -> Bool {
        length > 0 && other.length > 0 && location < other.end && other.location < end
    }
    public func shifted(by delta: Int) -> TextSpan {
        TextSpan(location: location + delta, length: length)
    }
}

public enum IssueKind: String, Sendable, Codable, CaseIterable { case spelling, grammar }

public struct WritingIssue: Identifiable, Hashable, Sendable {
    public var kind: IssueKind
    /// In the coordinates of the string that was checked (callers may shift it).
    public var span: TextSpan
    /// The text at `span` when checked. Used to detect stale fixes.
    public var flagged: String
    /// Grammar: the checker's description. Spelling: nil.
    public var message: String?
    /// Best first, at most `WritingLimits.maxSuggestions`. May be empty.
    public var suggestions: [String]
    /// Grammar only: the whole sentence the issue sits in, same coordinates as `span`.
    public var sentence: TextSpan?
    public var id: String { "\(kind.rawValue)-\(span.location)-\(span.length)-\(flagged)" }
    public init(kind: IssueKind, span: TextSpan, flagged: String, message: String? = nil,
                suggestions: [String] = [], sentence: TextSpan? = nil) {
        self.kind = kind
        self.span = span
        self.flagged = flagged
        self.message = message
        self.suggestions = suggestions
        self.sentence = sentence
    }
}

public enum WritingLimits {
    public static let liveCharacters = 4_000
    public static let selectionCharacters = 20_000
    public static let rewriteCharacters = 4_000
    public static let maxLiveIssues = 60
    public static let maxSuggestions = 5
}

// MARK: Checking

@MainActor
public protocol WritingChecking: AnyObject {
    /// Spelling and grammar issues in `text`, sorted by location.
    /// `complete` waits for every grammar result (panel); false returns quick results (as you type).
    /// Never throws; returns [] on failure or timeout.
    func check(_ text: String, complete: Bool) async -> [WritingIssue]
    /// Stops flagging this issue for the rest of the session. `text` is the string it was found in.
    func ignore(_ issue: WritingIssue, in text: String)
    /// Adds the word to the macOS user dictionary (shared with every app).
    func learn(_ word: String)
    /// Words the person chose to ignore, restored on start.
    func setIgnoredWords(_ words: [String])
}

// MARK: Rewriting

public enum RewriteTone: String, CaseIterable, Codable, Sendable, Identifiable {
    case proofread, clearer, shorter, friendlier, formal, confident
    public var id: String { rawValue }
    /// "Proofread", "Clearer", "Shorter", "Friendlier", "More Formal", "More Confident"
    public var title: String {
        switch self {
        case .proofread: "Proofread"
        case .clearer: "Clearer"
        case .shorter: "Shorter"
        case .friendlier: "Friendlier"
        case .formal: "More Formal"
        case .confident: "More Confident"
        }
    }
    /// "checkmark.circle", "lightbulb", "arrow.down.right.and.arrow.up.left", "face.smiling", "briefcase", "bolt"
    public var symbol: String {
        switch self {
        case .proofread: "checkmark.circle"
        case .clearer: "lightbulb"
        case .shorter: "arrow.down.right.and.arrow.up.left"
        case .friendlier: "face.smiling"
        case .formal: "briefcase"
        case .confident: "bolt"
        }
    }
}

public struct RewriteFailure: Error, Equatable, Sendable {
    public var message: String
    public init(_ message: String) {
        self.message = message
    }
}

public protocol WritingRewriting: Sendable {
    func prewarm() async
    /// Throws `RewriteFailure` with a message ready to show.
    func rewrite(_ text: String, tone: RewriteTone) async throws -> String
}

// MARK: Fields (Accessibility)

public enum FieldKind: Sendable, Equatable { case text, notText, unknown }

public struct FieldSnapshot: Equatable, Sendable {
    public var pid: pid_t
    public var bundleID: String?
    public var appName: String?
    public var field: AXHandle
    public var isSecure: Bool
    public var kind: FieldKind
    /// kAXNumberOfCharacters, when the app reports it.
    public var length: Int?
    /// kAXVisibleCharacterRange, when the app reports it.
    public var visible: TextSpan?
    /// kAXSelectedTextRange. Zero length = caret.
    public var selection: TextSpan?
    /// Focused window, AppKit global coordinates (bottom-left origin).
    public var windowFrame: CGRect?
    public init(pid: pid_t, bundleID: String? = nil, appName: String? = nil, field: AXHandle,
                isSecure: Bool = false, kind: FieldKind = .unknown, length: Int? = nil,
                visible: TextSpan? = nil, selection: TextSpan? = nil, windowFrame: CGRect? = nil) {
        self.pid = pid
        self.bundleID = bundleID
        self.appName = appName
        self.field = field
        self.isSecure = isSecure
        self.kind = kind
        self.length = length
        self.visible = visible
        self.selection = selection
        self.windowFrame = windowFrame
    }
}

public enum ReplaceOutcome: Equatable, Sendable {
    /// Text replaced through Accessibility and read back.
    case replaced
    /// The range is selected but could not be set; the caller pastes over it.
    case selectedOnly
    /// The text at the range is no longer `flagged`; nothing changed.
    case stale
    /// Could not select, or could not confirm; nothing more should be done.
    case failed
}

@MainActor
public protocol FieldAccessing: AnyObject {
    var isTrusted: Bool { get }
    /// The focused element of the front app (never Ultra Mac). Nil when there is none or Accessibility is off.
    /// Never reads text. A secure field comes back with `isSecure = true`.
    func focusedField() async -> FieldSnapshot?
    /// Text at `span`; nil for secure fields, out-of-range spans, or apps that refuse.
    func text(in field: FieldSnapshot, span: TextSpan) async -> String?
    /// Word boxes in AppKit global coordinates. Only plausible rects; missing keys = unknown.
    func bounds(in field: FieldSnapshot, spans: [TextSpan]) async -> [TextSpan: CGRect]
    func replace(_ span: TextSpan, expecting flagged: String, with replacement: String,
                 in field: FieldSnapshot) async -> ReplaceOutcome
}

public enum FieldEvent: Equatable, Sendable {
    case appChanged, focusChanged, valueChanged, selectionChanged, windowChanged, scrolled
}

@MainActor
public protocol FieldObserving: AnyObject {
    /// Starts delivering events for the front app. Calling start twice replaces the handler.
    func start(_ handler: @escaping @MainActor (FieldEvent) -> Void)
    func stop()
}

// MARK: Overlay

public struct UnderlineMark: Hashable, Sendable {
    public var id: String          // the issue's id
    public var kind: IssueKind
    public var rect: CGRect        // the word's box, AppKit global coordinates
    public init(id: String, kind: IssueKind, rect: CGRect) {
        self.id = id
        self.kind = kind
        self.rect = rect
    }
}

@MainActor
public protocol UnderlinePresenting: AnyObject {
    func show(_ marks: [UnderlineMark])
    func hide()
}

public struct SuggestionCardContent: Equatable, Sendable {
    public var issue: WritingIssue
    public var appName: String?
    public init(issue: WritingIssue, appName: String?) {
        self.issue = issue
        self.appName = appName
    }
}

@MainActor
public struct SuggestionCardActions {
    public var apply: (String) -> Void
    public var ignore: () -> Void
    public var learn: () -> Void          // shown for spelling only
    public var neverInApp: () -> Void
    public init(apply: @escaping (String) -> Void, ignore: @escaping () -> Void,
                learn: @escaping () -> Void, neverInApp: @escaping () -> Void) {
        self.apply = apply
        self.ignore = ignore
        self.learn = learn
        self.neverInApp = neverInApp
    }
}

@MainActor
public protocol SuggestionCardPresenting: AnyObject {
    var isVisible: Bool { get }
    /// `anchor` = the word's box, AppKit global coordinates.
    func show(_ content: SuggestionCardContent, anchor: CGRect, actions: SuggestionCardActions)
    func hide()
}

// MARK: Settings and app rules

public struct WritingSettings: Codable, Equatable, Sendable {
    public var underlineAsYouType = true
    public var underlineSpelling = true
    public var underlineGrammar = true
    /// Apps the person excluded (in addition to the built-in rules).
    public var excludedBundleIDs: [String] = []
    public var defaultTone: RewriteTone = .clearer
    public var debounceMilliseconds = 700
    public init() {}
    // Custom init(from:) using decodeIfPresent for every key, so older data decodes to defaults.
    public init(from decoder: any Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        underlineAsYouType = try values.decodeIfPresent(Bool.self, forKey: .underlineAsYouType) ?? underlineAsYouType
        underlineSpelling = try values.decodeIfPresent(Bool.self, forKey: .underlineSpelling) ?? underlineSpelling
        underlineGrammar = try values.decodeIfPresent(Bool.self, forKey: .underlineGrammar) ?? underlineGrammar
        excludedBundleIDs = try values.decodeIfPresent([String].self, forKey: .excludedBundleIDs) ?? excludedBundleIDs
        // A tone this version does not know must not lose the other settings.
        let tone = try values.decodeIfPresent(String.self, forKey: .defaultTone)
        defaultTone = tone.flatMap(RewriteTone.init(rawValue:)) ?? defaultTone
        debounceMilliseconds = try values.decodeIfPresent(Int.self, forKey: .debounceMilliseconds) ?? debounceMilliseconds
    }
}

public enum WritingAppAccess: Sendable, Equatable { case full, copyOnly, blocked }
