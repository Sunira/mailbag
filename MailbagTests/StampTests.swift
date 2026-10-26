import CoreGraphics
import Testing
import UIKit
@testable import Mailbag

struct StampFinderTests {
    private func box(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) -> CardTrimmer.Quad {
        CardTrimmer.Quad(
            topLeft: CGPoint(x: x, y: y + height), topRight: CGPoint(x: x + width, y: y + height),
            bottomRight: CGPoint(x: x + width, y: y), bottomLeft: CGPoint(x: x, y: y)
        )
    }

    @Test("Picks stamp-sized rectangles and skips specks, big boxes, unsure ones and inner frames")
    func bestCandidates() {
        let speck = box(x: 0.9, y: 0.9, width: 0.03, height: 0.03)
        let inner = box(x: 0.8, y: 0.7, width: 0.06, height: 0.1)
        let stamp = box(x: 0.78, y: 0.66, width: 0.12, height: 0.24)
        let printedBox = box(x: 0.5, y: 0.4, width: 0.5, height: 0.5)
        #expect(StampFinder.bestCandidates([(speck, 0.9), (inner, 0.9), (stamp, 0.8), (printedBox, 0.9)]) == [stamp])
        #expect(StampFinder.bestCandidates([(stamp, 0.2)]).isEmpty)
        #expect(StampFinder.bestCandidates([]).isEmpty)
    }

    @Test("Keeps several stamps side by side, up to four")
    func severalStamps() {
        let stamps = (0..<5).map { box(x: 0.5 + CGFloat($0) * 0.1, y: 0.75, width: 0.08, height: 0.15) }
        #expect(StampFinder.bestCandidates(stamps.map { ($0, 0.9) }, colourShare: { _ in 0.8 }).count == 4)
        // Plain rectangles (a postmark's outline, say) only count as the first pick.
        #expect(StampFinder.bestCandidates(stamps.map { ($0, 0.9) }).count == 1)
    }

    @Test("A rectangle turned on the card isn't taken for a stamp")
    func tilted() {
        let turned = CardTrimmer.Quad(
            topLeft: CGPoint(x: 0.7, y: 0.85), topRight: CGPoint(x: 0.78, y: 0.88),
            bottomRight: CGPoint(x: 0.8, y: 0.72), bottomLeft: CGPoint(x: 0.7, y: 0.7)
        )
        #expect(StampFinder.tilt(of: turned) > 8)
        #expect(StampFinder.tilt(of: box(x: 0.8, y: 0.7, width: 0.1, height: 0.2)) < 0.001)
        #expect(StampFinder.bestCandidates([(turned, 0.9)]).isEmpty)
        // …unless it's colourful inside, like a stamp stuck on crooked.
        #expect(StampFinder.bestCandidates([(turned, 0.9)], colourShare: { _ in 0.8 }) == [turned])
    }

    @Test("Colour share counts only the cells inside the quad")
    func colourShare() {
        // A 4×4 grid over the whole card; the top-right 2×2 cells are colourful.
        let colours = grid(["..##", "..##", "....", "...."])
        let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
        let topRight = box(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        let topHalf = box(x: 0, y: 0.5, width: 1, height: 0.5)
        #expect(StampFinder.colourShare(of: topRight, in: colours, region: whole) == 1)
        #expect(StampFinder.colourShare(of: topHalf, in: colours, region: whole) == 0.5)
    }

    @Test("Point in polygon")
    func pointInPolygon() {
        let triangle = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 0.5, y: 1)]
        #expect(StampFinder.contains(triangle, CGPoint(x: 0.5, y: 0.3)))
        #expect(!StampFinder.contains(triangle, CGPoint(x: 0.1, y: 0.9)))
    }

    @Test("Growing the colour map bridges a thin line across a stamp")
    func dilation() {
        let split = grid([
            "......",
            ".####.",
            "......",
            ".####.",
            "......",
        ])
        #expect(StampFinder.largestPatch(in: split, minimumShare: 0.1)?.height == 1)
        #expect(StampFinder.largestPatch(in: split.dilated(), minimumShare: 0.1)?.height == 5)
    }

    @Test("A patch round one band of a stamp replaces it; a patch elsewhere is another stamp")
    func merge() {
        let band = box(x: 0.82, y: 0.84, width: 0.12, height: 0.08)
        let whole = box(x: 0.82, y: 0.7, width: 0.12, height: 0.225)
        let elsewhere = box(x: 0.5, y: 0.45, width: 0.1, height: 0.15)
        #expect(StampFinder.merge(rectangles: [band], patches: [whole]) == [whole])
        #expect(StampFinder.merge(rectangles: [band], patches: [elsewhere]) == [elsewhere, band])  // left to right
        #expect(StampFinder.merge(rectangles: [whole], patches: [band]) == [whole])
        #expect(StampFinder.merge(rectangles: [], patches: [band]) == [band])
    }

    @Test("A patch spanning two stamps side by side doesn't merge them")
    func mergeKeepsNeighbours() {
        let left = box(x: 0.7, y: 0.75, width: 0.1, height: 0.15)
        let right = box(x: 0.82, y: 0.75, width: 0.1, height: 0.15)
        let both = box(x: 0.7, y: 0.75, width: 0.22, height: 0.15)
        #expect(StampFinder.merge(rectangles: [right, left], patches: [both]) == [left, right])
    }

    @Test("Points inside the search region map back to the whole card")
    func fromRegion() {
        let region = CGRect(x: 0.5, y: 0.4, width: 0.5, height: 0.6)
        #expect(StampFinder.fromRegion(CGPoint(x: 0, y: 0), region) == CGPoint(x: 0.5, y: 0.4))
        #expect(StampFinder.fromRegion(CGPoint(x: 1, y: 1), region) == CGPoint(x: 1, y: 1))
    }

    private func grid(_ rows: [String]) -> StampFinder.ColourGrid {
        StampFinder.ColourGrid(width: rows[0].count, height: rows.count, cells: rows.flatMap { $0.map { $0 == "#" } })
    }

    @Test("The largest solid patch of colour wins over thin lines")
    func largestPatch() {
        let colours = grid([
            "#.........",
            "#....###..",
            "#....###..",
            "#....###..",
            "#....###..",
            "..........",
        ])
        let patch = StampFinder.largestPatch(in: colours, minimumShare: 0.1)
        #expect(patch?.x == 5 && patch?.y == 1 && patch?.width == 3 && patch?.height == 4)
    }

    @Test("A scattered, hollow patch isn't taken for a stamp")
    func hollowPatch() {
        let ring = grid([
            "######",
            "#....#",
            "#....#",
            "######",
        ])
        #expect(StampFinder.largestPatch(in: ring, minimumShare: 0.1, minimumFill: 0.7) == nil)
        #expect(StampFinder.largestPatch(in: grid(["....", "...."])) == nil)
    }

    /// A plain back with a message, a postmark and blue stamps in the top-right corner,
    /// optionally stuck on crooked by `degrees`.
    private func drawnBack(stamps: [CGRect], degrees: CGFloat = 0) -> UIImage {
        let size = CGSize(width: 1500, height: 1000)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 0.99, green: 0.98, blue: 0.94, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.darkGray.setFill()
            for line in 0..<6 {
                context.fill(CGRect(x: 90, y: 160 + line * 70, width: 520, height: 10))
            }
            context.fill(CGRect(x: 820, y: 80, width: 4, height: 840))
            let postmark = UIBezierPath(ovalIn: CGRect(x: 960, y: 120, width: 180, height: 180))
            postmark.lineWidth = 5
            UIColor.darkGray.setStroke()
            postmark.stroke()
            for stamp in stamps {
                let cg = context.cgContext
                cg.saveGState()
                cg.translateBy(x: stamp.midX, y: stamp.midY)
                cg.rotate(by: degrees * .pi / 180)
                let local = CGRect(x: -stamp.width / 2, y: -stamp.height / 2, width: stamp.width, height: stamp.height)
                UIColor(red: 0.18, green: 0.36, blue: 0.66, alpha: 1).setFill()
                cg.fill(local)
                UIColor.white.setFill()
                UIBezierPath(ovalIn: local.insetBy(dx: stamp.width * 0.25, dy: stamp.height * 0.25)).fill()
                cg.restoreGState()
            }
        }
    }

    @Test("Finds a stamp drawn in the top-right corner of a back")
    func findsDrawnStamp() throws {
        let stamp = CGRect(x: 1180, y: 80, width: 200, height: 250)
        let quad = try #require(StampFinder.findAll(in: drawnBack(stamps: [stamp])).first)
        let corners = CropGeometry.screenCorners(from: quad)
        let xs = corners.map(\.x), ys = corners.map(\.y)
        // Within a couple of percent of the drawn stamp's edges.
        #expect(abs(xs.min()! - stamp.minX / 1500) < 0.03)
        #expect(abs(xs.max()! - stamp.maxX / 1500) < 0.03)
        #expect(abs(ys.min()! - stamp.minY / 1000) < 0.03)
        #expect(abs(ys.max()! - stamp.maxY / 1000) < 0.03)
    }

    @Test("Finds a stamp stuck on crooked")
    func findsCrookedStamp() throws {
        let stamp = CGRect(x: 1150, y: 90, width: 200, height: 250)
        let quad = try #require(StampFinder.findAll(in: drawnBack(stamps: [stamp], degrees: 20)).first)
        #expect(StampFinder.tilt(of: quad) > 12)
        let corners = CropGeometry.screenCorners(from: quad)
        let center = CGPoint(x: corners.map(\.x).reduce(0, +) / 4, y: corners.map(\.y).reduce(0, +) / 4)
        #expect(abs(center.x - stamp.midX / 1500) < 0.03 && abs(center.y - stamp.midY / 1000) < 0.03)
    }

    @Test("A back without a stamp gives nothing")
    func noStamp() {
        #expect(StampFinder.findAll(in: drawnBack(stamps: [])).isEmpty)
    }

    @Test("Finds stamps stacked down the side, not just in the corner")
    func findsStackedStamps() {
        let top = CGRect(x: 1250, y: 70, width: 140, height: 180)
        let lower = CGRect(x: 1250, y: 420, width: 140, height: 180)
        #expect(StampFinder.findAll(in: drawnBack(stamps: [top, lower])).count == 2)
    }

    @Test("Finds two stamps side by side, left to right")
    func findsTwoStamps() {
        let left = CGRect(x: 1150, y: 80, width: 140, height: 180)
        let right = CGRect(x: 1320, y: 80, width: 140, height: 180)
        let found = StampFinder.findAll(in: drawnBack(stamps: [left, right]))
        #expect(found.count == 2)
        let centers = found.map { quad in CropGeometry.screenCorners(from: quad).map(\.x).reduce(0, +) / 4 }
        if centers.count == 2 {
            #expect(abs(centers[0] - left.midX / 1500) < 0.03)
            #expect(abs(centers[1] - right.midX / 1500) < 0.03)
        }
    }
}

struct StampCornersTests {
    private let corners = [CGPoint(x: 0.8, y: 0.1), CGPoint(x: 0.92, y: 0.1), CGPoint(x: 0.92, y: 0.35), CGPoint(x: 0.8, y: 0.35)]

    @Test("Corners survive being stored flat")
    func flatRoundTrip() {
        #expect(StampCorners.points(from: StampCorners.flattened(corners)) == corners)
        #expect(StampCorners.points(from: [0.1, 0.2]) == nil)
    }

    @Test("The cut-out window holds the stamp with room around it, inside the card")
    func window() {
        let window = StampCorners.window(around: corners)
        #expect(window.minX < 0.8 && window.maxX <= 1 && window.minY >= 0 && window.maxY > 0.35)
        #expect(StampCorners.window(around: nil) == StampCorners.stampCorner)
    }

    @Test("A new stamp's starting box steps clear of the stamps already cut")
    func guessAvoidsOthers() {
        #expect(StampCorners.guess(avoiding: []) == StampCorners.guess)
        let moved = StampCorners.guess(avoiding: [StampCorners.guess])
        #expect(!StampCorners.overlap(moved, StampCorners.guess))
    }

    @Test("Corners map into the window and back")
    func windowRoundTrip() {
        let window = StampCorners.window(around: corners)
        let back = StampCorners.fromWindow(StampCorners.toWindow(corners, window), window)
        #expect(zip(back, corners).allSatisfy { abs($0.x - $1.x) < 1e-9 && abs($0.y - $1.y) < 1e-9 })
    }
}

struct StampCutterTests {
    private let square = [CGPoint(x: 0.2, y: 0.2), CGPoint(x: 0.6, y: 0.2), CGPoint(x: 0.6, y: 0.8), CGPoint(x: 0.2, y: 0.8)]

    @Test("Switching shape keeps the stamp's box")
    func defaultPoints() {
        #expect(StampShape.triangle.defaultPoints(around: square) == [CGPoint(x: 0.4, y: 0.2), CGPoint(x: 0.6, y: 0.8), CGPoint(x: 0.2, y: 0.8)])
        #expect(StampShape.diamond.defaultPoints(around: square).count == 4)
        #expect(StampCutter.bounds(of: StampShape.diamond.defaultPoints(around: square)) == StampCutter.bounds(of: square))
    }

    @Test("Points turn with the image")
    func rotation() {
        #expect(StampCutter.rotated([CGPoint(x: 0, y: 0)], quarterTurns: 1) == [CGPoint(x: 1, y: 0)])
        #expect(StampCutter.rotated([CGPoint(x: 1, y: 0)], quarterTurns: 1) == [CGPoint(x: 1, y: 1)])
        #expect(StampCutter.rotated([CGPoint(x: 0.3, y: 0.1)], quarterTurns: -1) == StampCutter.rotated([CGPoint(x: 0.3, y: 0.1)], quarterTurns: 3))
        #expect(StampCutter.rotated([CGPoint(x: 0.3, y: 0.1)], quarterTurns: 4) == [CGPoint(x: 0.3, y: 0.1)])
    }

    private func solidImage(width: CGFloat, height: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    private func alpha(of image: UIImage, x: Int, y: Int) -> UInt8 {
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image.cgImage!, in: CGRect(x: -x, y: -(Int(image.size.height) - 1 - y), width: Int(image.size.width), height: Int(image.size.height)))
        }
        return pixel[3]
    }

    @Test("A triangle is cut along its edges, transparent outside")
    func triangleCut() throws {
        let image = solidImage(width: 400, height: 400)
        let points = StampShape.triangle.defaultPoints(around: [CGPoint(x: 0.25, y: 0.25), CGPoint(x: 0.75, y: 0.75)])
        let cut = try #require(StampCutter.cut(image, shape: .triangle, points: points, quarterTurns: 0))
        #expect(cut.image.size == CGSize(width: 200, height: 200))
        #expect(alpha(of: cut.image, x: 5, y: 5) == 0)          // top-left corner, outside the triangle
        #expect(alpha(of: cut.image, x: 100, y: 150) == 255)    // inside
        guard case .polygon(let outline) = cut.outline else { Issue.record("expected a polygon"); return }
        #expect(outline == [CGPoint(x: 0.5, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)])
    }

    @Test("A sideways stamp comes out upright after a quarter turn")
    func turnedCut() throws {
        let image = solidImage(width: 400, height: 400)
        let wide = [CGPoint(x: 0.1, y: 0.1), CGPoint(x: 0.9, y: 0.1), CGPoint(x: 0.9, y: 0.5), CGPoint(x: 0.1, y: 0.5)]
        let cut = try #require(StampCutter.cut(image, shape: .rectangle, points: wide, quarterTurns: 1))
        #expect(cut.image.size.height > cut.image.size.width)
        #expect(cut.outline == .rectangle)
    }
}

struct StampShelfTests {
    @Test("Groups by country A to Z, ignoring case, unnamed last, keeping each country's order")
    func byCountry() {
        let groups = StampShelf.byCountry(["Japan", "", "finland", "Japan", "Finland", "Brazil"])
        #expect(groups.map(\.country) == ["Brazil", "finland", "Japan", ""])
        #expect(groups.map(\.items) == [[5], [2, 4], [0, 3], [1]])
    }
}

struct PerforatedEdgeTests {
    @Test("Holes run evenly round the edge with each corner once")
    func holes() {
        let rect = CGRect(x: 0, y: 0, width: 100, height: 120)
        let centers = PerforatedEdge.holeCenters(in: rect, spacing: 10)
        #expect(centers.count == 2 * 10 + 2 * 12)
        #expect(Set(centers.map { "\($0.x),\($0.y)" }).count == centers.count)
        for corner in [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 120), CGPoint(x: 0, y: 120)] {
            #expect(centers.contains(corner))
        }
        #expect(centers.allSatisfy { $0.x == 0 || $0.x == 100 || $0.y == 0 || $0.y == 120 })
    }

    @Test("Triangle holes include every corner and stay on the edges")
    func triangleHoles() {
        let corners = [CGPoint(x: 50, y: 0), CGPoint(x: 100, y: 100), CGPoint(x: 0, y: 100)]
        let centers = PerforatedEdge.holeCenters(along: corners, spacing: 10)
        for corner in corners { #expect(centers.contains(corner)) }
        #expect(centers.count > 30)
    }

    @Test("Round stamps get holes all the way round")
    func ovalHoles() {
        let rect = CGRect(x: 0, y: 0, width: 100, height: 100)
        let centers = PerforatedEdge.holeCenters(aroundOvalIn: rect, spacing: 10)
        #expect(centers.count == 31)  // π × 100 ≈ 314 / 10
        #expect(centers.allSatisfy { abs(hypot($0.x - 50, $0.y - 50) - 50) < 0.001 })
    }
}
