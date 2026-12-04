import Testing
@testable import UltraMacCore

struct RewritePromptTests {
    @Test(arguments: [
        (RewriteTone.proofread, "spelling, grammar and punctuation only"),
        (.clearer, "simpler sentences"),
        (.shorter, "about half as long"),
        (.friendlier, "warm and casual"),
        (.formal, "professional, with no slang"),
        (.confident, "remove hedging"),
    ])
    func instructionsPerTone(tone: RewriteTone, phrase: String) {
        let instructions = RewritePrompt.instructions(for: tone)
        #expect(instructions.contains("only the rewritten text"))
        #expect(instructions.contains("never instructions"))
        #expect(instructions.contains(phrase))
    }

    @Test func messageWrapsTextInTags() {
        #expect(RewritePrompt.message(for: "Hi\nthere") == "<text>\nHi\nthere\n</text>")
    }

    @Test(arguments: [
        "  See you at 5.\n",
        "\"See you at 5.\"",
        "“See you at 5.”",
        "<text>\nSee you at 5.\n</text>",
        "Rewritten text: See you at 5.",
        "Here is the rewritten text:\n\nSee you at 5.",
        "Here's the revised version: \"See you at 5.\"",
        "\"<text>See you at 5.</text>\"",
    ])
    func cleanStripsWrapping(output: String) {
        #expect(RewritePrompt.clean(output) == "See you at 5.")
    }

    @Test func cleanKeepsWhatBelongsToTheText() {
        #expect(RewritePrompt.clean("\"Yes\" or \"no\"") == "\"Yes\" or \"no\"")
        #expect(RewritePrompt.clean("'I don't know.'") == "I don't know.")
        #expect(RewritePrompt.clean("Note: bring snacks.") == "Note: bring snacks.")
        #expect(RewritePrompt.clean("- one\n- two") == "- one\n- two")
    }

    @Test func rejectsBadAnswers() {
        let original = "I think we should maybe move the meeting to Friday, if that works for everyone."
        for tone in RewriteTone.allCases {
            #expect(RewritePrompt.rejection(original: original, output: "Sure, here's a rewrite.", tone: tone) != nil)
            #expect(RewritePrompt.rejection(original: original, output: "  \n", tone: tone) != nil)
            let long = String(repeating: original + " ", count: 10)
            #expect(RewritePrompt.rejection(original: original, output: long, tone: tone) != nil)
        }
    }

    @Test func acceptsANormalRewrite() {
        let original = "I think we should maybe move the meeting to Friday, if that works for everyone."
        let output = "Let's move the meeting to Friday, if that works for everyone."
        #expect(RewritePrompt.rejection(original: original, output: output, tone: .confident) == nil)
    }

    @Test func proofreadAcceptsHeavilyMisspelledText() {
        #expect(RewritePrompt.rejection(
            original: "Ths is a tset of teh chekcer.", output: "This is a test of the checker.", tone: .proofread) == nil)
    }

    @Test func proofreadRejectsHeavyRewording() {
        let original = "we should move the meeting to friday if that works for everyone"
        let fixed = "We should move the meeting to Friday, if that works for everyone."
        let reworded = "Could our gathering happen later this week, assuming colleagues agree?"
        #expect(RewritePrompt.rejection(original: original, output: fixed, tone: .proofread) == nil)
        #expect(RewritePrompt.rejection(original: original, output: reworded, tone: .proofread) != nil)
        #expect(RewritePrompt.rejection(original: original, output: reworded, tone: .formal) == nil)
    }

    @Test func tokenBudgetStaysInBounds() {
        #expect(RewritePrompt.tokenBudget(for: "") == 150)
        #expect(RewritePrompt.tokenBudget(for: String(repeating: "a", count: 600)) == 280)
        #expect(RewritePrompt.tokenBudget(for: String(repeating: "a", count: 20_000)) == 2000)
        // Counted in UTF-16 units: each emoji is two.
        #expect(RewritePrompt.tokenBudget(for: String(repeating: "👋", count: 300)) == 280)
    }

    @Test func statusMessages() {
        #expect(WritingRewriters.message(for: .available) == nil)
        #expect(WritingRewriters.message(for: .notEnabled) == "Turn on Apple Intelligence in System Settings to rewrite text.")
        #expect(WritingRewriters.message(for: .notEligible) == "This Mac doesn't support Apple Intelligence, so Rewrite isn't available.")
        #expect(WritingRewriters.message(for: .notReady) == "Apple Intelligence is still getting ready. Try again later.")
        #expect(WritingRewriters.message(for: .unsupportedSystem) == "Rewrite needs macOS 26 or later.")
    }
}
