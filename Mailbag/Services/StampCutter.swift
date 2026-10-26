import UIKit

/// The outline a stamp is cut along. Most are rectangles, but triangles, diamonds
/// (a square stood on its point) and round stamps turn up too.
enum StampShape: String, CaseIterable, Hashable, Sendable {
    case rectangle, triangle, diamond, round

    var title: String { rawValue.capitalized }

    /// How many handles the cut-out screen shows: the polygon's corners, or for a
    /// round stamp four corners whose bounding box holds the oval.
    var handleCount: Int { self == .triangle ? 3 : 4 }

    /// Where the handles go for this shape, fitted to the box `around` spans
    /// (normalized, top-left origin), so switching shapes keeps the stamp's place.
    func defaultPoints(around points: [CGPoint]) -> [CGPoint] {
        let box = StampCutter.bounds(of: points)
        switch self {
        case .rectangle, .round:
            return [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY),
                    CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY)]
        case .triangle:
            return [CGPoint(x: box.midX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY)]
        case .diamond:
            return [CGPoint(x: box.midX, y: box.minY), CGPoint(x: box.maxX, y: box.midY),
                    CGPoint(x: box.midX, y: box.maxY), CGPoint(x: box.minX, y: box.midY)]
        }
    }
}

/// What a cut stamp looks like on the page: its outline within its own image
/// (normalized, top-left origin), so the perforations follow its edge.
enum StampOutline: Equatable, Sendable {
    case rectangle
    case oval
    case polygon([CGPoint])
}

/// Cuts a stamp out of (part of) a card's back along a shape, then turns it upright.
/// Rectangles are straightened, since a photographed stamp is rarely square on;
/// other shapes are cut along their outline with the rest left transparent.
enum StampCutter {
    struct Cut: Sendable {
        let image: UIImage
        let outline: StampOutline
    }

    /// The longest edge a kept stamp is stored at.
    static let maxDimension: CGFloat = 600

    /// - Parameters:
    ///   - points: the shape's handles, normalized within `image`, top-left origin.
    ///   - quarterTurns: turns applied after cutting (positive = clockwise).
    static func cut(_ image: UIImage, shape: StampShape, points: [CGPoint], quarterTurns: Int) -> Cut? {
        guard points.count == shape.handleCount else { return nil }
        switch shape {
        case .rectangle:
            let quad = CropGeometry.quad(fromScreen: points)
            guard let straightened = CardTrimmer.crop(image, to: quad) else { return nil }
            let turned = ImageProcessing.rotated(straightened, quarterTurns: quarterTurns)
            return Cut(image: ImageProcessing.normalized(turned, maxDimension: maxDimension), outline: .rectangle)
        case .triangle, .diamond, .round:
            let size = image.size
            let pixels = points.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
            let box = bounds(of: pixels).integral.intersection(CGRect(origin: .zero, size: size))
            guard box.width >= 2, box.height >= 2 else { return nil }

            let local = pixels.map { CGPoint(x: $0.x - box.minX, y: $0.y - box.minY) }
            let clip: UIBezierPath
            if shape == .round {
                clip = UIBezierPath(ovalIn: CGRect(origin: .zero, size: box.size))
            } else {
                clip = UIBezierPath()
                clip.move(to: local[0])
                local.dropFirst().forEach(clip.addLine(to:))
                clip.close()
            }
            let cutImage = transparentImage(size: box.size) { _ in
                clip.addClip()
                image.draw(at: CGPoint(x: -box.minX, y: -box.minY))
            }
            let outline: StampOutline = shape == .round
                ? .oval
                : .polygon(rotated(local.map { CGPoint(x: $0.x / box.width, y: $0.y / box.height) }, quarterTurns: quarterTurns))
            let turned = rotatedKeepingAlpha(cutImage, quarterTurns: quarterTurns)
            return Cut(image: scaledKeepingAlpha(turned, maxDimension: maxDimension), outline: outline)
        }
    }

    /// Normalized points turned with their image (positive = clockwise).
    static func rotated(_ points: [CGPoint], quarterTurns: Int) -> [CGPoint] {
        let turns = ((quarterTurns % 4) + 4) % 4
        return points.map { point in
            var p = point
            for _ in 0..<turns { p = CGPoint(x: 1 - p.y, y: p.x) }
            return p
        }
    }

    static func bounds(of points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .zero }
        return points.dropFirst().reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
    }

    // MARK: Images with transparency

    private static func transparentImage(size: CGSize, draw: (UIGraphicsImageRendererContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image(actions: draw)
    }

    private static func rotatedKeepingAlpha(_ image: UIImage, quarterTurns: Int) -> UIImage {
        let turns = ((quarterTurns % 4) + 4) % 4
        guard turns != 0 else { return image }
        let size = turns % 2 == 1 ? CGSize(width: image.size.height, height: image.size.width) : image.size
        return transparentImage(size: size) { context in
            context.cgContext.translateBy(x: size.width / 2, y: size.height / 2)
            context.cgContext.rotate(by: CGFloat(turns) * .pi / 2)
            image.draw(in: CGRect(x: -image.size.width / 2, y: -image.size.height / 2, width: image.size.width, height: image.size.height))
        }
    }

    private static func scaledKeepingAlpha(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let longest = max(image.size.width, image.size.height)
        guard longest > maxDimension else { return image }
        let scale = maxDimension / longest
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        return transparentImage(size: size) { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }
}
