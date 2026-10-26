import CoreGraphics
import UIKit
import Vision

/// Finds the stamp on the back of a postcard. Stamps go in the top-right corner,
/// so only that part of the back is searched: first for a stamp-shaped rectangle
/// (Vision), then, if none turns up, for the largest patch of colour, since a
/// stamp is usually the most colourful thing on an otherwise plain back.
///
/// Quads use Vision's normalized space (0–1, origin bottom-left), like `CardTrimmer`.
enum StampFinder {
    /// The part of the back that gets searched, in Vision's space: the top-right corner.
    static let searchRegion = CGRect(x: 0.45, y: 0.4, width: 0.55, height: 0.6)

    /// A stamp's size as a share of the whole back: big enough not to be a speck,
    /// small enough not to be a printed box or the card's own edge.
    static let areaRange: ClosedRange<CGFloat> = 0.004...0.12

    static func find(in image: UIImage) -> CardTrimmer.Quad? {
        guard let cgImage = ImageProcessing.normalized(image, maxDimension: 1600).cgImage else { return nil }
        let colours = colourGrid(of: cgImage)
        return choose(rectangle: findRectangle(in: cgImage, colours: colours), colourPatch: colours.flatMap(colourPatch(in:)))
    }

    /// The rectangle, unless the patch of colour around it is clearly bigger: lines
    /// across a stamp can make Vision outline just one band of it. A tilted
    /// rectangle is kept, since the square patch around it is bigger anyway.
    static func choose(rectangle: CardTrimmer.Quad?, colourPatch: CardTrimmer.Quad?) -> CardTrimmer.Quad? {
        guard let rectangle else { return colourPatch }
        guard tilt(of: rectangle) <= uprightTolerance,
              let colourPatch, colourPatch.area > rectangle.area * 1.3,
              bounds(of: colourPatch).insetBy(dx: -0.01, dy: -0.01).contains(center(of: rectangle)) else { return rectangle }
        return colourPatch
    }

    private static func bounds(of quad: CardTrimmer.Quad) -> CGRect {
        let points = [quad.topLeft, quad.topRight, quad.bottomRight, quad.bottomLeft]
        let xs = points.map(\.x), ys = points.map(\.y)
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }

    private static func center(of quad: CardTrimmer.Quad) -> CGPoint {
        let box = bounds(of: quad)
        return CGPoint(x: box.midX, y: box.midY)
    }

    /// Crops the stamp out and straightens it, sized for the album.
    static func stampImage(from image: UIImage, quad: CardTrimmer.Quad) -> UIImage? {
        CardTrimmer.crop(image, to: quad).map { ImageProcessing.normalized($0, maxDimension: 600) }
    }

    // MARK: Rectangles

    /// Degrees a rectangle may be turned and still count as sitting square on the card.
    static let uprightTolerance: Double = 8

    /// Picks the stamp from Vision's rectangles (in whole-image space): the largest
    /// confident one of a stamp's size. Stamps are sometimes stuck on crooked, but a
    /// tilted "rectangle" is just as often a square found inside a round postmark,
    /// so a tilted one only counts when it's mostly colour inside (`colourShare`).
    static func bestCandidate(
        _ candidates: [(quad: CardTrimmer.Quad, confidence: Float)],
        minimumConfidence: Float = 0.5,
        colourShare: (CardTrimmer.Quad) -> Double = { _ in 0 }
    ) -> CardTrimmer.Quad? {
        candidates
            .filter { $0.confidence >= minimumConfidence && areaRange.contains($0.quad.area) }
            .filter { tilt(of: $0.quad) <= uprightTolerance || colourShare($0.quad) >= 0.4 }
            .max { $0.quad.area < $1.quad.area }?
            .quad
    }

    /// The share of the search grid's cells inside `quad` (Vision space, whole image)
    /// that are colourful.
    static func colourShare(of quad: CardTrimmer.Quad, in grid: ColourGrid, region: CGRect = searchRegion) -> Double {
        let polygon = [quad.topLeft, quad.topRight, quad.bottomRight, quad.bottomLeft]
        var inside = 0, colourful = 0
        for y in 0..<grid.height {
            for x in 0..<grid.width {
                // Cell centre: grid rows run top-down, Vision's y runs bottom-up.
                let point = fromRegion(
                    CGPoint(x: (CGFloat(x) + 0.5) / CGFloat(grid.width), y: 1 - (CGFloat(y) + 0.5) / CGFloat(grid.height)),
                    region
                )
                guard contains(polygon, point) else { continue }
                inside += 1
                if grid[x, y] { colourful += 1 }
            }
        }
        return inside == 0 ? 0 : Double(colourful) / Double(inside)
    }

    /// Even-odd point-in-polygon test.
    static func contains(_ polygon: [CGPoint], _ point: CGPoint) -> Bool {
        var isInside = false
        var j = polygon.count - 1
        for i in polygon.indices {
            let a = polygon[i], b = polygon[j]
            if (a.y > point.y) != (b.y > point.y),
               point.x < (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x {
                isInside.toggle()
            }
            j = i
        }
        return isInside
    }

    /// How far the quad's top edge is turned from horizontal, in degrees (0–45).
    static func tilt(of quad: CardTrimmer.Quad) -> Double {
        let dx = Double(quad.topRight.x - quad.topLeft.x), dy = Double(quad.topRight.y - quad.topLeft.y)
        let degrees = abs(atan2(dy, dx) * 180 / .pi).truncatingRemainder(dividingBy: 90)
        return min(degrees, 90 - degrees)
    }

    /// Maps a point relative to `region` (Vision space) back into the whole image.
    static func fromRegion(_ point: CGPoint, _ region: CGRect) -> CGPoint {
        CGPoint(x: region.minX + point.x * region.width, y: region.minY + point.y * region.height)
    }

    private static func findRectangle(in cgImage: CGImage, colours: ColourGrid?) -> CardTrimmer.Quad? {
        let request = VNDetectRectanglesRequest()
        request.regionOfInterest = searchRegion
        // Stamps can be portrait or landscape: short side / long side from about 1:2 to square.
        request.minimumAspectRatio = 0.45
        request.maximumAspectRatio = 1
        request.minimumSize = 0.12
        request.minimumConfidence = 0.4
        request.quadratureTolerance = 15
        request.maximumObservations = 12

        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up)
        guard (try? handler.perform([request])) != nil else { return nil }
        // Rectangle observations come back in whole-image space, region of interest or not.
        let candidates = (request.results ?? []).map { observation in
            (quad: CardTrimmer.Quad(
                topLeft: observation.topLeft, topRight: observation.topRight,
                bottomRight: observation.bottomRight, bottomLeft: observation.bottomLeft
             ),
             confidence: observation.confidence)
        }
        return bestCandidate(candidates) { quad in colours.map { colourShare(of: quad, in: $0) } ?? 0 }
    }

    // MARK: Colour

    /// A coarse map of which cells are "colourful", row 0 at the top.
    struct ColourGrid: Equatable {
        let width: Int
        let height: Int
        var cells: [Bool]

        subscript(x: Int, y: Int) -> Bool { cells[y * width + x] }

        /// Grows every marked cell by one in each direction, bridging the thin
        /// cancellation lines that cut across a stamp.
        func dilated() -> ColourGrid {
            var grown = cells
            for y in 0..<height {
                for x in 0..<width where !self[x, y] {
                    grown[y * width + x] = (max(0, y - 1)...min(height - 1, y + 1)).contains { ny in
                        (max(0, x - 1)...min(width - 1, x + 1)).contains { nx in self[nx, ny] }
                    }
                }
            }
            return ColourGrid(width: width, height: height, cells: grown)
        }
    }

    /// Cell rectangle (top-left origin, in cells) of the largest connected patch of
    /// colour, if it's big and solid enough to be a stamp.
    static func largestPatch(in grid: ColourGrid, minimumShare: Double = 0.02, minimumFill: Double = 0.5) -> (x: Int, y: Int, width: Int, height: Int)? {
        var seen = [Bool](repeating: false, count: grid.cells.count)
        var best: (count: Int, minX: Int, minY: Int, maxX: Int, maxY: Int)?

        for start in grid.cells.indices where grid.cells[start] && !seen[start] {
            var stack = [start]
            seen[start] = true
            var count = 0
            var minX = Int.max, minY = Int.max, maxX = Int.min, maxY = Int.min
            while let index = stack.popLast() {
                count += 1
                let x = index % grid.width, y = index / grid.width
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
                for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
                where nx >= 0 && ny >= 0 && nx < grid.width && ny < grid.height {
                    let next = ny * grid.width + nx
                    if grid.cells[next] && !seen[next] {
                        seen[next] = true
                        stack.append(next)
                    }
                }
            }
            if count > (best?.count ?? 0) { best = (count, minX, minY, maxX, maxY) }
        }

        guard let best else { return nil }
        let width = best.maxX - best.minX + 1, height = best.maxY - best.minY + 1
        let share = Double(best.count) / Double(grid.cells.count)
        let fill = Double(best.count) / Double(width * height)
        guard share >= minimumShare, fill >= minimumFill else { return nil }
        return (best.minX, best.minY, width, height)
    }

    private static let gridSize = 64

    private static func colourPatch(in grid: ColourGrid) -> CardTrimmer.Quad? {
        let region = searchRegion
        guard let grown = largestPatch(in: grid.dilated()) else { return nil }
        // Undo the one-cell growth on each side.
        let patch = (x: grown.x + 1, y: grown.y + 1, width: max(1, grown.width - 2), height: max(1, grown.height - 2))

        // Cells (top-left origin) → region-relative Vision space → whole image.
        let left = CGFloat(patch.x) / CGFloat(grid.width)
        let right = CGFloat(patch.x + patch.width) / CGFloat(grid.width)
        let top = 1 - CGFloat(patch.y) / CGFloat(grid.height)
        let bottom = 1 - CGFloat(patch.y + patch.height) / CGFloat(grid.height)
        let quad = CardTrimmer.Quad(
            topLeft: fromRegion(CGPoint(x: left, y: top), region),
            topRight: fromRegion(CGPoint(x: right, y: top), region),
            bottomRight: fromRegion(CGPoint(x: right, y: bottom), region),
            bottomLeft: fromRegion(CGPoint(x: left, y: bottom), region)
        )
        return areaRange.contains(quad.area) ? quad : nil
    }

    /// The search region's colour grid.
    private static func colourGrid(of cgImage: CGImage) -> ColourGrid? {
        // The search region in pixels (Core Graphics crops from the top-left).
        let region = searchRegion
        let pixelRect = CGRect(
            x: region.minX * CGFloat(cgImage.width),
            y: (1 - region.maxY) * CGFloat(cgImage.height),
            width: region.width * CGFloat(cgImage.width),
            height: region.height * CGFloat(cgImage.height)
        ).integral
        return cgImage.cropping(to: pixelRect).flatMap(saturationGrid(of:))
    }

    /// Shrinks the image to a small grid and marks the saturated cells. Cancellation
    /// lines and handwriting are dark grey or ink, so they mostly stay unmarked.
    private static func saturationGrid(of image: CGImage) -> ColourGrid? {
        let size = gridSize
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }
        guard drawn else { return nil }

        var cells = [Bool](repeating: false, count: size * size)
        for i in 0..<(size * size) {
            let r = Double(pixels[i * 4]) / 255, g = Double(pixels[i * 4 + 1]) / 255, b = Double(pixels[i * 4 + 2]) / 255
            let maxC = max(r, g, b), minC = min(r, g, b)
            let saturation = maxC > 0 ? (maxC - minC) / maxC : 0
            cells[i] = saturation > 0.28 && maxC > 0.18
        }
        // The bitmap's first row is the top of the image.
        return ColourGrid(width: size, height: size, cells: cells)
    }
}
