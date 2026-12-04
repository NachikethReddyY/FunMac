import Foundation
import FoundationModels

public struct EmojiSuggestion: Equatable, Sendable {
    /// Best fit first.
    public var emoji: [String]
    /// What the model took the search to mean, in a few words.
    public var meaning: String
    public init(emoji: [String], meaning: String = "") {
        self.emoji = emoji
        self.meaning = meaning
    }
}

public protocol EmojiSuggesting: Sendable {
    func prewarm() async
    func suggest(for query: String) async throws -> EmojiSuggestion
}

@available(macOS 26.0, *)
@Generable
private struct EmojiAnswer {
    // Generated first, so the emoji are chosen for the meaning and idioms
    // like "break a leg" are not read word by word.
    @Guide(description: "What the person means, in a few plain words")
    var meaning: String
    @Guide(description: "3 to 5 emoji for that meaning, ordered from the best fit to the weakest", .count(3...5))
    var emoji: [String]
}

@available(macOS 26.0, *)
public actor AppleEmojiSuggester: EmojiSuggesting {
    private static let instructions = """
        You pick emoji for a search in an emoji picker. Judge what the words mean, including idioms, not the literal words. Order the emoji by how likely a person typing this wants to send them: the first is the single best. Prefer faces and gestures that show the feeling. Leave out weak or merely literal matches.
        """
    private var warmSession: LanguageModelSession?

    public init() {}

    public func prewarm() async {
        guard LocalModelStatus.current == .available else { return }
        let session = LanguageModelSession(instructions: Self.instructions)
        session.prewarm()
        warmSession = session
    }

    public func suggest(for query: String) async throws -> EmojiSuggestion {
        guard LocalModelStatus.current == .available else { throw SuggesterError.modelUnavailable }
        // Each query gets a fresh context so prior user searches cannot affect it.
        // The prewarmed session is only held to keep the model loaded: answering
        // from it gave noticeably worse picks for idioms on macOS 27.
        let session = LanguageModelSession(instructions: Self.instructions)
        // The macOS 27 SDK renamed this argument; older SDKs only have `sampling`.
        #if compiler(>=6.4)
        let options = GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 120)
        #else
        let options = GenerationOptions(sampling: .greedy, maximumResponseTokens: 120)
        #endif
        let response = try await session.respond(to: "Search: \(query.prefix(200))", generating: EmojiAnswer.self, options: options)
        return EmojiSuggestion(emoji: response.content.emoji, meaning: response.content.meaning)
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
