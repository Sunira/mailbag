import Foundation
import Testing
import UIKit
@testable import Mailbag

struct RegisterSiteTests {
    private let postcrossing = URL(string: "https://www.postcrossing.com/receive")!

    @Test("Pages on the site we opened, with or without www, get the script")
    func sameSite() {
        #expect(RegisterForm.isSameSite(URL(string: "https://www.postcrossing.com/login"), as: postcrossing))
        #expect(RegisterForm.isSameSite(URL(string: "https://postcrossing.com/receive"), as: postcrossing))
        #expect(RegisterForm.isSameSite(URL(string: "https://forum.postcrossing.com/"), as: postcrossing))
    }

    @Test("Other sites, look-alikes and plain http are left alone")
    func otherSites() {
        #expect(!RegisterForm.isSameSite(URL(string: "https://example.com/upload"), as: postcrossing))
        #expect(!RegisterForm.isSameSite(URL(string: "https://notpostcrossing.com/"), as: postcrossing))
        #expect(!RegisterForm.isSameSite(URL(string: "https://postcrossing.com.example.net/"), as: postcrossing))
        #expect(!RegisterForm.isSameSite(URL(string: "http://www.postcrossing.com/receive"), as: postcrossing))
        #expect(!RegisterForm.isSameSite(nil, as: postcrossing))
    }
}

struct AIRetryTests {
    @Test("Busy and overloaded replies are retried; a rejected key isn't")
    func retryable() {
        #expect(AIReader.retryableStatuses.contains(429))
        #expect(AIReader.retryableStatuses.contains(529))
        #expect(!AIReader.retryableStatuses.contains(401))
        #expect(!AIReader.retryableStatuses.contains(400))
    }

    @Test("Waits as long as the server asks, up to 20 seconds, else 2 then 6")
    func delay() {
        #expect(AIReader.retryDelay(attempt: 1, retryAfter: "5") == 5)
        #expect(AIReader.retryDelay(attempt: 1, retryAfter: "120") == 20)
        #expect(AIReader.retryDelay(attempt: 1, retryAfter: nil) == 2)
        #expect(AIReader.retryDelay(attempt: 2, retryAfter: "soon") == 6)
    }

    @Test("A reply cut off at the length limit says so")
    func truncated() throws {
        let claude = Data(#"{"stop_reason": "max_tokens", "content": [{"type": "text", "text": "{\"text\": \"Dear"}]}"#.utf8)
        #expect(throws: AIReaderError.truncated) { try AIReader.extractText(from: claude, provider: .claude) }
        let openAI = Data(#"{"status": "incomplete", "incomplete_details": {"reason": "max_output_tokens"}, "output": []}"#.utf8)
        #expect(throws: AIReaderError.truncated) { try AIReader.extractText(from: openAI, provider: .openAI) }
    }
}

@MainActor
struct LetterDraftOrderTests {
    private func page() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { _ in }
    }

    @Test("Moving and removing pages keeps the unedited transcript in page order")
    func followsPages() async {
        let draft = LetterDraft(pages: [page(), page(), page()], envelope: [], penPal: nil)
        draft.transcript = ""
        // Fill in readings by hand through the same path a reading takes.
        draft.testUseTexts(["one", "two", "three"])
        #expect(draft.transcript == "one\n\ntwo\n\nthree")

        draft.movePage(at: 0, by: 1)
        #expect(draft.transcript == "two\n\none\n\nthree")

        draft.removePage(at: 2)
        #expect(draft.transcript == "two\n\none")
    }

    @Test("An edited transcript is left alone when pages move")
    func editedStays() {
        let draft = LetterDraft(pages: [page(), page()], envelope: [], penPal: nil)
        draft.testUseTexts(["one", "two"])
        draft.transcript = "My own notes"
        draft.movePage(at: 0, by: 1)
        #expect(draft.transcript == "My own notes")
    }
}

struct SaveFailureMessageTests {
    private struct Failure: LocalizedError {
        var errorDescription: String?
    }

    @Test("Says what failed, the reason, and what to try")
    func withReason() {
        let message = SaveFailure.message(for: Failure(errorDescription: "The disk is full."))
        #expect(message.hasPrefix("Mailbag couldn’t save your latest change. The disk is full."))
        #expect(message.contains("free space"))
    }

    @Test("Still reads well without a reason")
    func withoutReason() {
        let message = SaveFailure.message(for: Failure(errorDescription: " "))
        #expect(message == "Mailbag couldn’t save your latest change. If this keeps happening, check that your iPhone has free space, then restart Mailbag.")
    }
}
