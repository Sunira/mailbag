import CoreGraphics
import UIKit

/// Trims a letter page out of a photo, but only when what `CardTrimmer` found is
/// plausibly the whole sheet. A page with writing on only part of it can fool the
/// rectangle detection into picking a block of lines or a corner, and cropping to
/// that loses most of the letter, so anything else leaves the photo uncropped.
enum LetterPageTrimmer {
    /// The page should fill at least this much of the photo (normalized area).
    static let minimumArea: CGFloat = 0.35
    /// Long edge over short edge: A4 is 1.41, US Letter 1.29, A5 notepaper 1.41.
    static let aspectRange: ClosedRange<CGFloat> = 1.2...1.6

    /// Whether `quad` (Vision's normalized corners) looks like a whole page in a
    /// photo of `imageSize` pixels. Pure, so it's tested.
    static func isPlausiblePage(_ quad: CardTrimmer.Quad, imageSize: CGSize) -> Bool {
        guard imageSize.width > 0, imageSize.height > 0, quad.area >= minimumArea else { return false }
        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * imageSize.width, y: p.y * imageSize.height) }
        func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(point(a).x - point(b).x, point(a).y - point(b).y) }
        let width = (distance(quad.topLeft, quad.topRight) + distance(quad.bottomLeft, quad.bottomRight)) / 2
        let height = (distance(quad.topLeft, quad.bottomLeft) + distance(quad.topRight, quad.bottomRight)) / 2
        let short = min(width, height), long = max(width, height)
        guard short > 0 else { return false }
        return aspectRange.contains(long / short)
    }

    /// The straightened page, or nil when there's no plausible page to trim to.
    /// `upright` must already be normalized to `.up`.
    static func trimmed(_ upright: UIImage) -> UIImage? {
        guard let cgImage = upright.cgImage,
              let quad = CardTrimmer.detectCard(in: upright),
              isPlausiblePage(quad, imageSize: CGSize(width: cgImage.width, height: cgImage.height))
        else { return nil }
        return CardTrimmer.crop(upright, to: quad)
    }
}
