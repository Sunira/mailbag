import SwiftUI

/// A stamp's outline: a rectangle with round perforation holes bitten out of every edge.
struct PerforatedEdge: Shape {
    /// Radius of each hole.
    var radius: CGFloat = 3.5
    /// Target distance between hole centres; adjusted so holes land on both corners.
    var spacing: CGFloat = 10

    func path(in rect: CGRect) -> Path {
        var holes = Path()
        for center in Self.holeCenters(in: rect, spacing: spacing) {
            holes.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
        }
        return Path(rect).subtracting(holes)
    }

    /// Hole centres along the four edges, evenly spaced, each corner exactly once.
    static func holeCenters(in rect: CGRect, spacing: CGFloat) -> [CGPoint] {
        guard rect.width > 0, rect.height > 0, spacing > 0 else { return [] }
        func steps(_ length: CGFloat) -> Int { max(1, Int((length / spacing).rounded())) }
        let across = steps(rect.width), down = steps(rect.height)
        var centers: [CGPoint] = []
        for i in 0..<across {  // top and bottom edges, corners included on the left
            let x = rect.minX + rect.width * CGFloat(i) / CGFloat(across)
            centers.append(CGPoint(x: x, y: rect.minY))
            centers.append(CGPoint(x: x, y: rect.maxY))
        }
        for j in 0...down {  // the right edge, both corners included
            centers.append(CGPoint(x: rect.maxX, y: rect.minY + rect.height * CGFloat(j) / CGFloat(down)))
        }
        for j in 1..<down {  // the left edge between its corners
            centers.append(CGPoint(x: rect.minX, y: rect.minY + rect.height * CGFloat(j) / CGFloat(down)))
        }
        return centers
    }
}

/// A stamp cut from a card's back, on a Card-coloured margin with a perforated edge,
/// lifted off the paper by a small shadow.
struct PerforatedStamp: View {
    let image: UIImage?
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
        .background(Palette.card)
        .clipShape(PerforatedEdge(radius: holeRadius, spacing: holeRadius * 2.9))
        .shadow(color: Palette.ink.opacity(0.22), radius: 3, y: 2)
    }
}

/// Loads a card's stamp image off the main actor whenever it changes.
struct StampImage: View {
    let postcard: Postcard
    var width: CGFloat
    @State private var image: UIImage?

    var body: some View {
        PerforatedStamp(image: image, width: width)
            .task(id: postcard.stampImageData) {
                let data = postcard.stampImageData
                image = await Task.detached(priority: .userInitiated) {
                    data.flatMap(UIImage.init(data:))
                }.value
            }
    }
}
