import CoreGraphics
import Testing
@testable import Mailbag

struct CardSmootherTests {
    private func quad(_ dx: CGFloat = 0) -> CardTrimmer.Quad {
        CardTrimmer.Quad(
            topLeft: CGPoint(x: 0.2 + dx, y: 0.8), topRight: CGPoint(x: 0.8 + dx, y: 0.8),
            bottomRight: CGPoint(x: 0.8 + dx, y: 0.3), bottomLeft: CGPoint(x: 0.2 + dx, y: 0.3)
        )
    }

    @Test("Eases toward small moves and jumps on big ones")
    func easesAndSnaps() {
        var smoother = CardSmoother()
        let first = smoother.update(with: quad(), at: 0)
        #expect(first == quad())
        let eased = smoother.update(with: quad(0.1), at: 0.05)
        #expect(abs((eased?.topLeft.x ?? 0) - 0.235) < 1e-9)   // 35% of the way
        let jumped = smoother.update(with: quad(0.4), at: 0.1)
        #expect(jumped == quad(0.4))
    }

    @Test("Rides out brief misses, then lets go")
    func holdsThroughMisses() {
        var smoother = CardSmoother()
        smoother.update(with: quad(), at: 0)
        let held = smoother.update(with: nil, at: 0.3)
        #expect(held == quad())
        let dropped = smoother.update(with: nil, at: 0.5)
        #expect(dropped == nil)
    }

    @Test("Lines corners up when Vision names them in a different order")
    func matchesCorners() {
        let original = quad()
        let renamed = CardTrimmer.Quad(
            topLeft: original.topRight, topRight: original.bottomRight,
            bottomRight: original.bottomLeft, bottomLeft: original.topLeft
        )
        #expect(renamed.matchingCorners(of: original) == original)
    }

    @Test("Guides only turn after the card has read the other way for a moment")
    func orientationHysteresis() {
        var guides = GuideOrientation()
        guides.update(cardIsPortrait: true, at: 0)
        #expect(!guides.isPortrait)
        guides.update(cardIsPortrait: false, at: 0.2)   // back again: timer resets
        guides.update(cardIsPortrait: true, at: 0.3)
        #expect(!guides.isPortrait)
        guides.update(cardIsPortrait: true, at: 0.61)
        #expect(guides.isPortrait)
    }
}
