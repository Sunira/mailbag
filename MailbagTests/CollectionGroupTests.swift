import Testing
@testable import Mailbag

@MainActor
struct CollectionGroupTests {
    private func card(_ direction: PostcardDirection, registered: Bool = false) -> Postcard {
        let postcard = Postcard(postcrossingID: "FI-1", country: "Finland", date: .now, message: "",
                                direction: direction, frontImageData: nil, backImageData: nil, thumbnailData: nil)
        postcard.isRegistered = registered
        return postcard
    }

    @Test("Each card belongs to exactly one group")
    func groupOf() {
        #expect(CollectionFilter.group(of: card(.received)) == .received)
        #expect(CollectionFilter.group(of: card(.received, registered: true)) == .received)
        #expect(CollectionFilter.group(of: card(.sent, registered: true)) == .sent)
        #expect(CollectionFilter.group(of: card(.sent)) == .travelling)
    }

    @Test("Moving a card puts it in the chosen group", arguments: CollectionFilter.allCases)
    func moveLandsInGroup(target: CollectionFilter) {
        for start in [card(.received), card(.received, registered: true), card(.sent), card(.sent, registered: true)] {
            target.move(start)
            #expect(CollectionFilter.group(of: start) == target)
            #expect(target.includes(start))
        }
    }

    @Test("Switching direction clears the registered flag")
    func directionChangeClearsFlag() {
        let postcard = card(.sent, registered: true)
        CollectionFilter.received.move(postcard)
        #expect(postcard.direction == .received)
        #expect(!postcard.isRegistered)
    }

    @Test("Staying received keeps the registered flag")
    func sameDirectionKeepsFlag() {
        let postcard = card(.received, registered: true)
        CollectionFilter.received.move(postcard)
        #expect(postcard.isRegistered)
    }
}

@MainActor
struct CollectionPagesTests {
    @Test("Every card appears on exactly one page")
    func exclusivePages() {
        for (direction, registered) in [(PostcardDirection.received, false), (.received, true), (.sent, false), (.sent, true)] {
            let postcard = Postcard(postcrossingID: "", country: "", date: .now, message: "", direction: direction,
                                    frontImageData: nil, backImageData: nil, thumbnailData: nil)
            postcard.isRegistered = registered
            let pages = CollectionFilter.allCases.filter { $0.includes(postcard) }
            #expect(pages == [CollectionFilter.group(of: postcard)])
        }
    }
}
