import CoreGraphics
import Testing
@testable import Mailbag

struct CardTrimmerTests {
    private func quad(inset: CGFloat) -> CardTrimmer.Quad {
        CardTrimmer.Quad(
            topLeft: CGPoint(x: inset, y: 1 - inset), topRight: CGPoint(x: 1 - inset, y: 1 - inset),
            bottomRight: CGPoint(x: 1 - inset, y: inset), bottomLeft: CGPoint(x: inset, y: inset)
        )
    }

    @Test("Area of a centered rectangle")
    func area() {
        #expect(abs(quad(inset: 0.25).area - 0.25) < 0.0001)
    }

    @Test("Picks the largest confident card-sized rectangle")
    func picksLargest() {
        let small = quad(inset: 0.3), large = quad(inset: 0.1)
        #expect(CardTrimmer.bestCandidate([(small, 0.9), (large, 0.9)]) == large)
    }

    @Test("Leaves the image alone when unsure or when the card already fills the frame")
    func conservative() {
        #expect(CardTrimmer.bestCandidate([(quad(inset: 0.1), 0.5)]) == nil)      // low confidence
        #expect(CardTrimmer.bestCandidate([(quad(inset: 0.01), 0.99)]) == nil)    // nothing to trim
        #expect(CardTrimmer.bestCandidate([(quad(inset: 0.4), 0.99)]) == nil)     // too small to be the card
        #expect(CardTrimmer.bestCandidate([]) == nil)
    }
}
