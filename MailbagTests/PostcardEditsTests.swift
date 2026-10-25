import Foundation
import Testing
@testable import Mailbag

@MainActor
struct PostcardEditsTests {
    private func card(_ direction: PostcardDirection = .received, registered: Bool = false) -> Postcard {
        let postcard = Postcard(postcrossingID: "FI-123", country: "Finland", date: .distantPast, message: "Hei!",
                                direction: direction, frontImageData: nil, backImageData: nil, thumbnailData: nil)
        postcard.isRegistered = registered
        return postcard
    }

    @Test("Starts as an exact copy, so there are no changes yet")
    func copyHasNoChanges() {
        let postcard = card()
        #expect(PostcardEdits(postcard) == PostcardEdits(postcard))
    }

    @Test("Saving writes tidied values back")
    func applyTidies() {
        let postcard = card()
        var edits = PostcardEdits(postcard)
        edits.postcrossingID = "  de-4567890 "
        edits.country = " Germany\n"
        edits.message = "  Greetings from Berlin  "
        edits.apply(to: postcard)
        #expect(postcard.postcrossingID == "DE-4567890")
        #expect(postcard.country == "Germany")
        #expect(postcard.message == "Greetings from Berlin")
    }

    @Test("Nothing changes on the card until apply")
    func noChangeUntilApply() {
        let postcard = card()
        var edits = PostcardEdits(postcard)
        edits.country = "Japan"
        #expect(postcard.country == "Finland")
    }

    @Test("Changing direction clears the registered flag; keeping it doesn't")
    func directionAndFlag() {
        let kept = card(.received, registered: true)
        var sameDirection = PostcardEdits(kept)
        sameDirection.country = "Norway"
        sameDirection.apply(to: kept)
        #expect(kept.isRegistered)

        let switched = card(.received, registered: true)
        var newDirection = PostcardEdits(switched)
        newDirection.direction = .sent
        newDirection.apply(to: switched)
        #expect(switched.direction == .sent)
        #expect(!switched.isRegistered)
    }
}
