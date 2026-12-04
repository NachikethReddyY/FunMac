import Foundation
import FoundationModels

@available(macOS 26.0, *)
@Generable
struct RewriteAnswer {
    @Guide(description: "Only the rewritten text, in the same language as the original")
    var text: String
}

/// Rewrites text with the language model built into macOS. It runs on this Mac only:
/// no network, no account, and the text is never logged or kept.
@available(macOS 26.0, *)
public actor AppleWritingRewriter: WritingRewriting {
    /// Held only to keep the model loaded. It never sees any text.
    private var warmSession: LanguageModelSession?

    public init() {}

    private static var model: SystemLanguageModel {
        SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)
    }

    private static func makeSession(for tone: RewriteTone) -> LanguageModelSession {
        LanguageModelSession(model: model, instructions: RewritePrompt.instructions(for: tone))
    }

    public func prewarm() async {
        guard LocalModelStatus.current == .available else { return }
        let session = Self.makeSession(for: .proofread)
        session.prewarm()
        warmSession = session
    }

    public func rewrite(_ text: String, tone: RewriteTone) async throws -> String {
        if let message = WritingRewriters.message(for: LocalModelStatus.current) {
            throw RewriteFailure(message)
        }
        guard text.utf16.count <= WritingLimits.rewriteCharacters else {
            throw RewriteFailure("Rewrite works on up to 4,000 characters. Select less text.")
        }
        let answer: String
        do {
            // A fresh session per request, so earlier text cannot leak into this answer.
            let session = Self.makeSession(for: tone)
            let options = GenerationOptions(
                temperature: tone == .proofread ? 0 : 0.4,
                maximumResponseTokens: RewritePrompt.tokenBudget(for: text))
            answer = try await session.respond(
                to: RewritePrompt.message(for: text), generating: RewriteAnswer.self, options: options
            ).content.text
        } catch {
            throw RewriteFailure("Apple Intelligence couldn't rewrite this. Try a shorter or different selection.")
        }
        let output = RewritePrompt.clean(answer)
        guard RewritePrompt.rejection(original: text, output: output, tone: tone) == nil else {
            throw RewriteFailure("Apple Intelligence's answer didn't fit the text, so it was left out.")
        }
        return output
    }
}

public enum WritingRewriters {
    public static func makeDefault() -> (any WritingRewriting)? {
        // Readiness is checked per request, so turning Apple Intelligence on needs no restart.
        guard #available(macOS 26.0, *) else { return nil }
        return AppleWritingRewriter()
    }

    public static func message(for status: LocalModelStatus) -> String? {
        switch status {
        case .available: nil
        case .notEnabled: "Turn on Apple Intelligence in System Settings to rewrite text."
        case .notEligible: "This Mac doesn't support Apple Intelligence, so Rewrite isn't available."
        case .notReady: "Apple Intelligence is still getting ready. Try again later."
        case .unsupportedSystem: "Rewrite needs macOS 26 or later."
        }
    }

    public static let timeout: Duration = .seconds(20)
}
