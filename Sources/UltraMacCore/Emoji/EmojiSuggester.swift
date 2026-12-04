import Foundation
import FoundationModels

public struct EmojiSuggestion: Equatable, Sendable {
    public var emoji: [String]
    public var keywords: [String]
    public init(emoji: [String], keywords: [String]) {
        self.emoji = emoji
        self.keywords = keywords
    }
}

/// What the on-device model is told besides the typed words.
public struct EmojiSuggestionContext: Equatable, Sendable {
    /// Loose local matches, as "emoji name".
    public var related: [String]
    /// What this person pastes most, as "emoji name".
    public var frequent: [String]
    public init(related: [String] = [], frequent: [String] = []) {
        self.related = related
        self.frequent = frequent
    }

    func prompt(for query: String) -> String {
        var lines = ["Search: \(query.prefix(200))"]
        if !related.isEmpty { lines.append("Loosely related: " + related.joined(separator: "; ")) }
        if !frequent.isEmpty { lines.append("Often used: " + frequent.joined(separator: "; ")) }
        return lines.joined(separator: "\n")
    }
}

public protocol EmojiSuggesting: Sendable {
    func prewarm() async
    func suggest(for query: String, context: EmojiSuggestionContext) async throws -> EmojiSuggestion
}

@available(macOS 26.0, *)
@Generable
private struct EmojiAnswer {
    @Guide(description: "Up to 6 standard Unicode emoji that best express the request, best first", .count(0...6))
    var emoji: [String]
    @Guide(description: "Up to 4 simple English words someone would search an emoji picker with, such as laugh or celebrate", .count(0...4))
    var keywords: [String]
}

@available(macOS 26.0, *)
public actor AppleEmojiSuggester: EmojiSuggesting {
    private static let instructions = """
        Someone searched an emoji picker. Suggest the standard Unicode emoji closest to what the search means, not just its literal words. The "Loosely related" and "Often used" lists are only hints: ignore any that do not fit the meaning. Return only emoji and short English search words in the requested fields.
        """
    private var warmSession: LanguageModelSession?

    public init() {}

    public func prewarm() async {
        guard LocalModelStatus.current == .available else { return }
        let session = LanguageModelSession(instructions: Self.instructions)
        session.prewarm()
        warmSession = session
    }

    public func suggest(for query: String, context: EmojiSuggestionContext) async throws -> EmojiSuggestion {
        guard LocalModelStatus.current == .available else { throw SuggesterError.modelUnavailable }
        // Each query gets a fresh context so prior user searches cannot affect it.
        let session = LanguageModelSession(instructions: Self.instructions)
        // The macOS 27 SDK renamed this argument; older SDKs only have `sampling`.
        #if compiler(>=6.4)
        let options = GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 80)
        #else
        let options = GenerationOptions(sampling: .greedy, maximumResponseTokens: 80)
        #endif
        let response = try await session.respond(to: context.prompt(for: query), generating: EmojiAnswer.self, options: options)
        return EmojiSuggestion(emoji: response.content.emoji, keywords: response.content.keywords)
    }

    private enum SuggesterError: Error { case modelUnavailable }
}

public enum EmojiSuggestions {
    public static func makeDefault() -> (any EmojiSuggesting)? {
        // Readiness is checked per request, so turning Apple Intelligence on needs no restart.
        guard #available(macOS 26.0, *) else { return nil }
        return AppleEmojiSuggester()
    }

    public static func message(for status: LocalModelStatus) -> String? {
        switch status {
        case .available: nil
        case .notEnabled: "Turn on Apple Intelligence in System Settings to get suggestions."
        case .notEligible: "This Mac doesn't support Apple Intelligence."
        case .notReady: "Apple Intelligence is still getting ready. Try again later."
        case .unsupportedSystem: "Suggestions need macOS 26 or later."
        }
    }

    public static let timeout: Duration = .seconds(6)
}
