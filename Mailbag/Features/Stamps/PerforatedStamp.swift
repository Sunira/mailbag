import SwiftUI

/// A stamp's outline with round perforation holes bitten out of every edge:
/// a rectangle, an oval, or any polygon (triangles and diamonds).
struct PerforatedEdge: Shape {
    var outline: StampOutline = .rectangle
    /// Radius of each hole.
    var radius: CGFloat = 3.5
    /// Target distance between hole centres; adjusted so holes land on every corner.
    var spacing: CGFloat = 10

    func path(in rect: CGRect) -> Path {
        let base: Path
        let centers: [CGPoint]
        switch outline {
        case .rectangle:
            base = Path(rect)
            centers = Self.holeCenters(in: rect, spacing: spacing)
        case .oval:
            base = Path(ellipseIn: rect)
            centers = Self.holeCenters(aroundOvalIn: rect, spacing: spacing)
        case .polygon(let points):
            let corners = points.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) }
            var polygon = Path()
            polygon.addLines(corners)
            polygon.closeSubpath()
            base = polygon
            centers = Self.holeCenters(along: corners, spacing: spacing)
        }
        var holes = Path()
        for center in centers {
            holes.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
        }
        return base.subtracting(holes)
    }

    /// Hole centres along a closed polygon's edges, evenly spaced, each corner exactly once.
    static func holeCenters(along corners: [CGPoint], spacing: CGFloat) -> [CGPoint] {
        guard corners.count >= 3, spacing > 0 else { return [] }
        var centers: [CGPoint] = []
        for (index, start) in corners.enumerated() {
            let end = corners[(index + 1) % corners.count]
            let length = hypot(end.x - start.x, end.y - start.y)
            let steps = max(1, Int((length / spacing).rounded()))
            for step in 0..<steps {
                let t = CGFloat(step) / CGFloat(steps)
                centers.append(CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t))
            }
        }
        return centers
    }

    static func holeCenters(in rect: CGRect, spacing: CGFloat) -> [CGPoint] {
        guard rect.width > 0, rect.height > 0 else { return [] }
        return holeCenters(along: [
            CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY),
        ], spacing: spacing)
    }

    /// Hole centres round an oval, spaced by (approximate) distance along its edge.
    static func holeCenters(aroundOvalIn rect: CGRect, spacing: CGFloat) -> [CGPoint] {
        guard rect.width > 0, rect.height > 0, spacing > 0 else { return [] }
        let a = rect.width / 2, b = rect.height / 2
        // Ramanujan's approximation of the perimeter.
        let perimeter = CGFloat.pi * (3 * (a + b) - sqrt((3 * a + b) * (a + 3 * b)))
        let count = max(8, Int((perimeter / spacing).rounded()))
        return (0..<count).map { i in
            let angle = 2 * CGFloat.pi * CGFloat(i) / CGFloat(count)
            return CGPoint(x: rect.midX + a * cos(angle), y: rect.midY + b * sin(angle))
        }
    }
}

/// A stamp cut from a card's back, on a Card-coloured margin with a perforated edge
/// that follows its shape, lifted off the paper by a small shadow.
struct PerforatedStamp: View {
    let image: UIImage?
    var outline: StampOutline = .rectangle
    /// Width of the drawn stamp; the height follows the image.
    var width: CGFloat

    private var margin: CGFloat { max(4, width * 0.06) }
    private var holeRadius: CGFloat { max(2.5, width * 0.035) }

    private var aspectRatio: CGFloat {
        guard let image, image.size.height > 0 else { return 0.8 }
        // Very long or flat crops are almost always a bad cut; keep the tile stamp-like.
        return min(1.6, max(0.6, image.size.width / image.size.height))
    }

    var body: some View {
        let innerWidth = width - 2 * margin
        let innerHeight = innerWidth / aspectRatio
        let edge = PerforatedEdge(outline: outline, radius: holeRadius, spacing: holeRadius * 2.9)
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Palette.hairline
            }
        }
        .frame(width: innerWidth, height: innerHeight)
        .clipped()
        .padding(margin)
        .background {
            // Shaped stamps are transparent outside their outline, so the margin shows round them.
            if outline != .rectangle { edge.fill(Palette.card) }
        }
        .background(outline == .rectangle ? Palette.card : .clear)
        .clipShape(edge)
        .shadow(color: Palette.ink.opacity(0.22), radius: 3, y: 2)
    }
}

/// Loads a card's stamp image off the main actor whenever it changes.
struct StampImage: View {
    let postcard: Postcard
    var width: CGFloat
    @State private var image: UIImage?

    var body: some View {
        PerforatedStamp(image: image, outline: postcard.stampOutline, width: width)
            .task(id: postcard.stampImageData) {
                let data = postcard.stampImageData
                image = await Task.detached(priority: .userInitiated) {
                    data.flatMap(UIImage.init(data:))
                }.value
            }
    }
}
