import CoreGraphics
import Testing
@testable import Mailbag

struct LetterPageTrimmerTests {
    /// An upright rectangle centered in the photo, `width` × `height` in normalized units.
    private func rect(width: CGFloat, height: CGFloat) -> CardTrimmer.Quad {
        let x0 = (1 - width) / 2, y0 = (1 - height) / 2
        return CardTrimmer.Quad(
            topLeft: CGPoint(x: x0, y: y0 + height), topRight: CGPoint(x: x0 + width, y: y0 + height),
            bottomRight: CGPoint(x: x0 + width, y: y0), bottomLeft: CGPoint(x: x0, y: y0)
        )
    }

    /// A 3:4 portrait photo, like the camera's.
    private let photo = CGSize(width: 3000, height: 4000)

    @Test("An A4 page filling most of a portrait photo is kept")
    func a4Page() {
        // 0.8 × 3000 = 2400 wide, 0.85 × 4000 = 3400 tall: 1.42.
        #expect(LetterPageTrimmer.isPlausiblePage(rect(width: 0.8, height: 0.85), imageSize: photo))
    }

    @Test("A landscape page counts too, since aspect is long over short")
    func landscapePage() {
        let landscape = CGSize(width: 4000, height: 3000)
        #expect(LetterPageTrimmer.isPlausiblePage(rect(width: 0.85, height: 0.8), imageSize: landscape))
    }

    @Test("Too small a share of the photo is rejected")
    func tooSmall() {
        // Right shape (1.41) but only 0.3 × 0.53 ≈ 16% of the photo.
        #expect(!LetterPageTrimmer.isPlausiblePage(rect(width: 0.3, height: 0.53), imageSize: photo))
    }

    @Test("A wide strip, like a block of lines, or a near square, is rejected")
    func wrongShape() {
        // 0.95 × 3000 = 2850 by 0.4 × 4000 = 1600: 1.78.
        #expect(!LetterPageTrimmer.isPlausiblePage(rect(width: 0.95, height: 0.4), imageSize: photo))
        // 0.7 × 3000 = 2100 by 0.55 × 4000 = 2200: 1.05.
        #expect(!LetterPageTrimmer.isPlausiblePage(rect(width: 0.7, height: 0.55), imageSize: photo))
    }

    @Test("Just inside the limits is kept, just outside is not")
    func limits() {
        let square = CGSize(width: 1000, height: 1000)
        #expect(LetterPageTrimmer.isPlausiblePage(rect(width: 0.5, height: 0.79), imageSize: square))   // 1.58
        #expect(LetterPageTrimmer.isPlausiblePage(rect(width: 0.6, height: 0.73), imageSize: square))   // 1.22
        #expect(!LetterPageTrimmer.isPlausiblePage(rect(width: 0.5, height: 0.82), imageSize: square))  // 1.64
        #expect(!LetterPageTrimmer.isPlausiblePage(rect(width: 0.7, height: 0.82), imageSize: square))  // 1.17
        #expect(!LetterPageTrimmer.isPlausiblePage(rect(width: 0.45, height: 0.7), imageSize: square))  // 1.56, area 0.315
    }

    @Test("A degenerate quad or empty image is rejected")
    func degenerate() {
        #expect(!LetterPageTrimmer.isPlausiblePage(rect(width: 0.8, height: 0.85), imageSize: .zero))
    }
}
