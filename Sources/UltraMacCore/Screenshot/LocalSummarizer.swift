import Foundation
import FoundationModels

/// Whether the on-device language model can be used on this Mac.
public enum LocalModelStatus: Equatable, Sendable {
    case available
    case notEnabled
    case notEligible
    case notReady
    case unsupportedSystem

    /// Shown in Settings under the naming toggle.
    public var message: String {
        switch self {
        case .available: "Ready. Runs on this Mac, free, with nothing sent anywhere."
        case .notEnabled: "Turn on Apple Intelligence in System Settings to name screenshots."
        case .notEligible: "This Mac does not support Apple Intelligence, so screenshots keep their default names."
        case .notReady: "The on-device model is still downloading. Try again later."
        case .unsupportedSystem: "Naming needs macOS 26 or later."
        }
    }

    /// The model's status on this Mac right now.
    public static var current: LocalModelStatus {
        guard #available(macOS 26.0, *) else { return .unsupportedSystem }
        switch SystemLanguageModel.default.availability {
        case .available:
            return .available
        case .unavailable(.deviceNotEligible):
            return .notEligible
        case .unavailable(.appleIntelligenceNotEnabled):
            return .notEnabled
        case .unavailable(_):
            return .notReady
        }
    }
}

/// The structured answer the model fills in: one short title.
@available(macOS 26.0, *)
@Generable
struct ScreenshotTitle {
    @Guide(description: "A title of two to four plain words in Title Case: no times, dates, brackets, placeholders, or hyphens.")
    let title: String
}

/// A session created ahead of time, so the model is loaded by the time the
/// text is ready. Used once, then dropped, so no earlier screenshot leaks into
/// the next answer.
@MainActor
enum SummaryWarmup {
    @available(macOS 26.0, *)
    static var session: LanguageModelSession?
}

/// Names a screenshot from the text found in it, using the model that ships
/// with macOS. Runs entirely on this Mac: no account, no key, no network.
public enum LocalSummarizer {
    /// Only the start of the text is needed for a title; less input is faster.
    public static let maxInputCharacters = 1500
    static let maxResponseTokens = 16
    static let instructions = """
        You name screenshots. You are given text recognized from a screenshot \
        and reply with a short title that says what the screenshot shows. \
        Use plain words only: no times, dates, brackets, placeholders, or hyphens.
        """

    /// Loads the model in the background. Call it when a capture starts, so the
    /// model is ready when the text is.
    @MainActor
    public static func prewarm() {
        guard #available(macOS 26.0, *), LocalModelStatus.current == .available else { return }
        let session = LanguageModelSession(instructions: instructions)
        session.prewarm()
        SummaryWarmup.session = session
    }

    /// A short title for `text`, or nil when there is nothing to name it from.
    @MainActor
    public static func summarize(_ text: String) async throws -> String? {
        let clipped = String(text.prefix(maxInputCharacters)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clipped.isEmpty else { return nil }
        guard #available(macOS 26.0, *) else { return nil }
        let session = SummaryWarmup.session ?? LanguageModelSession(instructions: instructions)
        SummaryWarmup.session = nil
        let options = GenerationOptions(maximumResponseTokens: maxResponseTokens)
        let response = try await session.respond(to: clipped, generating: ScreenshotTitle.self, options: options)
        return response.content.title
    }
}
