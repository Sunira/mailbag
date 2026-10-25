import SwiftUI

/// Country outlines from Natural Earth (public domain, 1:110m), already projected to
/// Equal Earth when WorldMap.json was made. Coordinates are in a `width` × `height`
/// space. Countries too small for the outlines (Singapore, Malta…) are single points.
struct WorldMapData: Decodable, Sendable {
    let width: Double
    let height: Double
    /// Country code → rings, each a flat `[x, y, x, y, …]` list.
    let shapes: [String: [[Double]]]
    /// Country code → `[x, y]`.
    let dots: [String: [Double]]

    static let shared: WorldMapData = {
        guard
            let url = Bundle.main.url(forResource: "WorldMap", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let map = try? JSONDecoder().decode(WorldMapData.self, from: data)
        else {
            assertionFailure("Missing or unreadable WorldMap.json")
            return WorldMapData(width: 1000, height: 440, shapes: [:], dots: [:])
        }
        return map
    }()

    /// Whether the map can show this country at all.
    func contains(_ code: String) -> Bool {
        shapes[code] != nil || dots[code] != nil
    }

    /// The part of a country to zoom to: its largest piece, so France isn't framed
    /// together with French Guiana, or the US with Alaska.
    func focusRect(for code: String) -> CGRect? {
        if let rings = shapes[code] {
            return rings.map(Self.bounds(of:)).max { $0.width * $0.height < $1.width * $1.height }
        }
        if let dot = dots[code], dot.count == 2 {
            return CGRect(x: dot[0], y: dot[1], width: 0, height: 0)
        }
        return nil
    }

    private static func bounds(of ring: [Double]) -> CGRect {
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for i in stride(from: 0, to: ring.count - 1, by: 2) {
            minX = min(minX, ring[i]); maxX = max(maxX, ring[i])
            minY = min(minY, ring[i + 1]); maxY = max(maxY, ring[i + 1])
        }
        return minX.isFinite ? CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY) : .null
    }

    /// Maps map coordinates into a view: the whole world fitted and centred, or one
    /// country centred with room around it for its neighbours.
    static func transform(world: CGSize, focus: CGRect?, in size: CGSize) -> CGAffineTransform {
        var frame = CGRect(origin: .zero, size: world)
        if let focus {
            let margin = world.width * 0.05
            frame = focus.insetBy(dx: -max(focus.width * 0.8, margin), dy: -max(focus.height * 0.8, margin))
        }
        guard frame.width > 0, frame.height > 0 else { return .identity }
        let scale = min(size.width / frame.width, size.height / frame.height)
        return CGAffineTransform(
            a: scale, b: 0, c: 0, d: scale,
            tx: size.width / 2 - frame.midX * scale,
            ty: size.height / 2 - frame.midY * scale
        )
    }
}

@MainActor
private enum WorldMapPaths {
    static let all: [(code: String, path: Path)] = WorldMapData.shared.shapes.map { code, rings in
        let path = Path { path in
            for ring in rings where ring.count >= 6 {
                path.move(to: CGPoint(x: ring[0], y: ring[1]))
                for i in stride(from: 2, to: ring.count - 1, by: 2) {
                    path.addLine(to: CGPoint(x: ring[i], y: ring[i + 1]))
                }
                path.closeSubpath()
            }
        }
        return (code, path)
    }
}

/// A flat paper-and-ink world map with some countries filled in.
struct WorldMapView: View {
    /// Country codes to fill.
    var filled: Set<String>
    var fill: Color
    /// Zooms to this country and paints it airmail red; the rest of `filled` goes pale.
    var focus: String? = nil

    var body: some View {
        let map = WorldMapData.shared
        let paths = WorldMapPaths.all
        let focusRect = focus.flatMap(map.focusRect(for:))
        let paleFill = fill.opacity(0.35)

        Canvas { context, size in
            let transform = WorldMapData.transform(
                world: CGSize(width: map.width, height: map.height), focus: focusRect, in: size
            )
            let edge: CGFloat = focusRect == nil ? 0.4 : 0.8

            for (code, path) in paths {
                let color: Color =
                    if code == focus { Palette.airmailRed }
                    else if filled.contains(code) { focusRect == nil ? fill : paleFill }
                    else { Palette.hairline }
                let placed = path.applying(transform)
                context.fill(placed, with: .color(color))
                context.stroke(placed, with: .color(Palette.card), lineWidth: edge)
            }

            // Small countries only show once they're filled in, or the map turns to confetti.
            for (code, dot) in map.dots where dot.count == 2 && (filled.contains(code) || code == focus) {
                let center = CGPoint(x: dot[0], y: dot[1]).applying(transform)
                let radius: CGFloat = code == focus ? 5 : 3
                let circle = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
                context.fill(circle, with: .color(code == focus ? Palette.airmailRed : fill))
                context.stroke(circle, with: .color(Palette.card), lineWidth: 1)
            }
        }
        .aspectRatio(focus == nil ? map.width / map.height : nil, contentMode: .fit)
    }
}
