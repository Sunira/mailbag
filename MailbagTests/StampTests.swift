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

    @Test("Picks the largest stamp-sized rectangle and skips specks, big boxes and unsure ones")
    func bestCandidate() {
        let speck = box(x: 0.9, y: 0.9, width: 0.03, height: 0.03)
        let inner = box(x: 0.8, y: 0.7, width: 0.06, height: 0.1)
        let stamp = box(x: 0.78, y: 0.66, width: 0.12, height: 0.24)
        let printedBox = box(x: 0.5, y: 0.4, width: 0.5, height: 0.5)
        #expect(StampFinder.bestCandidate([(speck, 0.9), (inner, 0.9), (stamp, 0.8), (printedBox, 0.9)]) == stamp)
        #expect(StampFinder.bestCandidate([(stamp, 0.2)]) == nil)
        #expect(StampFinder.bestCandidate([]) == nil)
    }

    @Test("A rectangle turned on the card isn't taken for a stamp")
    func tilted() {
        let turned = CardTrimmer.Quad(
            topLeft: CGPoint(x: 0.7, y: 0.85), topRight: CGPoint(x: 0.78, y: 0.88),
            bottomRight: CGPoint(x: 0.8, y: 0.72), bottomLeft: CGPoint(x: 0.7, y: 0.7)
        )
        #expect(StampFinder.tilt(of: turned) > 8)
        #expect(StampFinder.tilt(of: box(x: 0.8, y: 0.7, width: 0.1, height: 0.2)) < 0.001)
        #expect(StampFinder.bestCandidate([(turned, 0.9)]) == nil)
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

    @Test("A bigger patch of colour around the rectangle wins; an unrelated one doesn't")
    func choose() {
        let band = box(x: 0.82, y: 0.84, width: 0.12, height: 0.08)
        let whole = box(x: 0.82, y: 0.7, width: 0.12, height: 0.225)
        let elsewhere = box(x: 0.5, y: 0.45, width: 0.2, height: 0.2)
        #expect(StampFinder.choose(rectangle: band, colourPatch: whole) == whole)
        #expect(StampFinder.choose(rectangle: band, colourPatch: elsewhere) == band)
        #expect(StampFinder.choose(rectangle: whole, colourPatch: band) == whole)
        #expect(StampFinder.choose(rectangle: nil, colourPatch: band) == band)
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

    /// A plain back with a message, a postmark and a blue stamp in the top-right corner.
    private func drawnBack(stamp: CGRect?) -> UIImage {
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
            if let stamp {
                UIColor(red: 0.18, green: 0.36, blue: 0.66, alpha: 1).setFill()
                context.fill(stamp)
                UIColor.white.setFill()
                UIBezierPath(ovalIn: stamp.insetBy(dx: stamp.width * 0.25, dy: stamp.height * 0.25)).fill()
            }
        }
    }

    @Test("Finds a stamp drawn in the top-right corner of a back")
    func findsDrawnStamp() throws {
        let stamp = CGRect(x: 1180, y: 80, width: 200, height: 250)
        let quad = try #require(StampFinder.find(in: drawnBack(stamp: stamp)))
        let corners = CropGeometry.screenCorners(from: quad)
        let xs = corners.map(\.x), ys = corners.map(\.y)
        // Within a couple of percent of the drawn stamp's edges.
        #expect(abs(xs.min()! - stamp.minX / 1500) < 0.03)
        #expect(abs(xs.max()! - stamp.maxX / 1500) < 0.03)
        #expect(abs(ys.min()! - stamp.minY / 1000) < 0.03)
        #expect(abs(ys.max()! - stamp.maxY / 1000) < 0.03)
    }

    @Test("A back without a stamp gives nothing")
    func noStamp() {
        #expect(StampFinder.find(in: drawnBack(stamp: nil)) == nil)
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
        #expect(StampCorners.window(around: nil) == CGRect(x: 0.5, y: 0, width: 0.5, height: 0.55))
    }

    @Test("Corners map into the window and back")
    func windowRoundTrip() {
        let window = StampCorners.window(around: corners)
        let back = StampCorners.fromWindow(StampCorners.toWindow(corners, window), window)
        #expect(zip(back, corners).allSatisfy { abs($0.x - $1.x) < 1e-9 && abs($0.y - $1.y) < 1e-9 })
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
}
