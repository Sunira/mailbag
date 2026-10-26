import CoreGraphics
import UIKit
import Vision

/// Finds the stamps on the back of a postcard. Stamps go in the top-right corner,
/// so only the right side of the back is searched: for stamp-shaped rectangles (Vision)
/// and for patches of colour, since stamps are usually the most colourful things
/// on an otherwise plain back. A card can carry several.
///
/// Quads use Vision's normalized space (0–1, origin bottom-left), like `CardTrimmer`.
enum StampFinder {
    /// The part of the back that gets searched, in Vision's space: the right side,
    /// top three quarters, where stamps go (several can run down or across it).
    static let searchRegion = CGRect(x: 0.4, y: 0.25, width: 0.6, height: 0.75)

    /// A stamp's size as a share of the whole back: big enough not to be a speck,
    /// small enough not to be a printed box or the card's own edge.
    static let areaRange: ClosedRange<CGFloat> = 0.004...0.12

    /// The most stamps one card is expected to carry.
    static let maximumStamps = 4

    /// Every stamp found on the back, left to right (at most `maximumStamps`).
    static func findAll(in image: UIImage) -> [CardTrimmer.Quad] {
        guard let cgImage = ImageProcessing.normalized(image, maxDimension: 1600).cgImage else { return [] }
        let colours = colourGrid(of: cgImage)
        return merge(rectangles: findRectangles(in: cgImage, colours: colours), patches: colours.map(colourPatches(in:)) ?? [])
    }

    /// Combines Vision's rectangles with the patches of colour. A patch that holds
    /// exactly one upright rectangle and is clearly bigger replaces it (lines across
    /// a stamp can make Vision outline just one band of it); one that holds two or
    /// more is several stamps side by side, so the rectangles stay; one that
    /// covers no rectangle is a stamp Vision missed.
    static func merge(rectangles: [CardTrimmer.Quad], patches: [CardTrimmer.Quad]) -> [CardTrimmer.Quad] {
        var stamps = rectangles
        for patch in patches {
            let box = bounds(of: patch).insetBy(dx: -0.01, dy: -0.01)
            let inside = stamps.indices.filter { box.contains(center(of: stamps[$0])) }
            if inside.isEmpty {
                let isCovered = stamps.contains { bounds(of: $0).contains(center(of: patch)) }
                if !isCovered { stamps.append(patch) }
            } else if inside.count == 1, let index = inside.first,
                      tilt(of: stamps[index]) <= uprightTolerance, patch.area > stamps[index].area * 1.3 {
                stamps[index] = patch
            }
        }
        return Array(stamps.prefix(maximumStamps)).sorted { center(of: $0).x < center(of: $1).x }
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

    /// Picks the stamps from Vision's rectangles (in whole-image space): confident
    /// ones of a stamp's size, largest first, skipping any that sit on one already
    /// picked (a stamp's inner frame, say). Vision also outlines round postmarks,
    /// so beyond the first pick only colourful rectangles count, and so does a
    /// tilted one (stamps are sometimes stuck on crooked).
    static func bestCandidates(
        _ candidates: [(quad: CardTrimmer.Quad, confidence: Float)],
        minimumConfidence: Float = 0.5,
        colourShare: (CardTrimmer.Quad) -> Double = { _ in 0 }
    ) -> [CardTrimmer.Quad] {
        let plausible = candidates
            .filter { $0.confidence >= minimumConfidence && areaRange.contains($0.quad.area) }
            .map(\.quad)
            .sorted { $0.area > $1.area }
        var picked: [CardTrimmer.Quad] = []
        for quad in plausible where picked.count < maximumStamps {
            let overlapsPicked = picked.contains {
                bounds(of: $0).contains(center(of: quad)) || bounds(of: quad).contains(center(of: $0))
            }
            guard !overlapsPicked else { continue }
            let isUpright = tilt(of: quad) <= uprightTolerance
            let needsColour = !isUpright || !picked.isEmpty
            if !needsColour || colourShare(quad) >= 0.4 { picked.append(quad) }
        }
        return picked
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

    private static func findRectangles(in cgImage: CGImage, colours: ColourGrid?) -> [CardTrimmer.Quad] {
        let request = VNDetectRectanglesRequest()
        request.regionOfInterest = searchRegion
        // Stamps can be portrait or landscape: short side / long side from about 1:2 to square.
        request.minimumAspectRatio = 0.45
        request.maximumAspectRatio = 1
        request.minimumSize = 0.08
        request.minimumConfidence = 0.4
        request.quadratureTolerance = 15
        request.maximumObservations = 16

        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up)
        guard (try? handler.perform([request])) != nil else { return [] }
        // Rectangle observations come back in whole-image space, region of interest or not.
        let candidates = (request.results ?? []).map { observation in
            (quad: CardTrimmer.Quad(
                topLeft: observation.topLeft, topRight: observation.topRight,
                bottomRight: observation.bottomRight, bottomLeft: observation.bottomLeft
             ),
             confidence: observation.confidence)
        }
        return bestCandidates(candidates) { quad in colours.map { colourShare(of: quad, in: $0) } ?? 0 }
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

    typealias CellRect = (x: Int, y: Int, width: Int, height: Int)

    /// Cell rectangles (top-left origin, in cells) of the connected patches of colour
    /// big and solid enough to be stamps, largest first.
    static func patches(in grid: ColourGrid, minimumShare: Double = 0.02, minimumFill: Double = 0.5) -> [CellRect] {
        var seen = [Bool](repeating: false, count: grid.cells.count)
        var found: [(count: Int, rect: CellRect)] = []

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
            let width = maxX - minX + 1, height = maxY - minY + 1
            let share = Double(count) / Double(grid.cells.count)
            let fill = Double(count) / Double(width * height)
            if share >= minimumShare, fill >= minimumFill {
                found.append((count, (minX, minY, width, height)))
            }
        }
        return found.sorted { $0.count > $1.count }.map(\.rect)
    }

    /// The largest patch of colour that could be a stamp.
    static func largestPatch(in grid: ColourGrid, minimumShare: Double = 0.02, minimumFill: Double = 0.5) -> CellRect? {
        patches(in: grid, minimumShare: minimumShare, minimumFill: minimumFill).first
    }

    private static let gridSize = 64

    private static func colourPatches(in grid: ColourGrid) -> [CardTrimmer.Quad] {
        let region = searchRegion
        return patches(in: grid.dilated()).prefix(maximumStamps).compactMap { grown in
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
