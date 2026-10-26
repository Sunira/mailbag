import Foundation
import SwiftData

/// One stamp cut from a postcard's back. A card can carry several.
///
/// Like `Postcard`, every stored property has a default so CloudKit sync can be
/// switched on later.
@Model
final class Stamp {
    @Attribute(.externalStorage) var imageData: Data?
    /// Where the cut-out handles sat on the back (four corners, or three for a
    /// triangle), normalized with the origin at the top-left, flattened x, y…
    /// Empty when unknown, e.g. after the back was rotated or cropped.
    var corners: [Double] = []
    /// `StampShape` raw value: the outline the stamp was cut along.
    var shapeRaw: String = StampShape.rectangle.rawValue
    /// Quarter turns (clockwise) applied after cutting, so a stamp stuck on sideways stands upright.
    var turns: Int = 0
    /// The outline within the stamp's own image for triangles and diamonds
    /// (normalized, flattened x, y…); empty for rectangles and round stamps.
    var outlinePoints: [Double] = []
    /// Left-to-right position among the card's stamps.
    var order: Int = 0
    var createdAt: Date = Date.now
    var postcard: Postcard?

    init(imageData: Data?, order: Int) {
        self.imageData = imageData
        self.order = order
        self.createdAt = .now
    }
}
