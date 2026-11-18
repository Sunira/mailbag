import SwiftUI
import SwiftData

extension Stamp {
    var shape: StampShape {
        get { StampShape(rawValue: shapeRaw) ?? .rectangle }
        set { shapeRaw = newValue.rawValue }
    }

    /// Where the cut-out handles sat on the back (top-left origin), if known.
    var screenCorners: [CGPoint]? {
        get { StampCorners.points(from: corners) }
        set { corners = newValue.map(StampCorners.flattened) ?? [] }
    }

    /// How the kept stamp is outlined on the page.
    var outline: StampOutline {
        switch shape {
        case .rectangle: .rectangle
        case .round: .oval
        case .triangle, .diamond: StampCorners.points(from: outlinePoints).map(StampOutline.polygon) ?? .rectangle
        }
    }

    /// Replaces this stamp with one cut by hand on the cut-out screen.
    @MainActor
    func update(with cut: StampCutter.Cut, shape: StampShape, corners: [CGPoint]?, quarterTurns: Int) async {
        guard let data = await Self.encoded(cut, shape: shape) else { return }
        imageData = data
        apply(cut, shape: shape, corners: corners, quarterTurns: quarterTurns)
        modelContext?.saveReportingFailure()
    }

    fileprivate func apply(_ cut: StampCutter.Cut, shape: StampShape, corners: [CGPoint]?, quarterTurns: Int) {
        self.screenCorners = corners
        self.shape = shape
        self.turns = quarterTurns
        if case .polygon(let points) = cut.outline {
            outlinePoints = StampCorners.flattened(points)
        } else {
            outlinePoints = []
        }
    }

    /// Only shaped stamps need transparency around them.
    fileprivate static func encoded(_ cut: StampCutter.Cut, shape: StampShape) async -> Data? {
        let image = cut.image
        return await Task.detached(priority: .userInitiated) {
            shape == .rectangle ? image.jpegData(compressionQuality: 0.85) : image.pngData()
        }.value
    }
}

/// A card's stamps: finding them, adding one by hand and removing them.
extension Postcard {
    /// The card's stamps, left to right.
    var sortedStamps: [Stamp] {
        (stamps ?? []).sorted { ($0.order, $0.createdAt) < ($1.order, $1.createdAt) }
    }

    var hasStamps: Bool { !(stamps ?? []).isEmpty }

    /// Searches the back for stamps and keeps every one it finds. Runs once per
    /// card; a card whose stamps were removed isn't searched again.
    /// - Parameter back: the back image when it's already in memory (just scanned).
    @MainActor
    func findStamps(in back: UIImage? = nil) async {
        guard !stampsSearched else { return }
        let data = back == nil ? backImageData : nil
        let found = await Task.detached(priority: .utility) { () -> [(Data, [CGPoint])] in
            guard let image = back ?? data.flatMap(UIImage.init(data:)) else { return [] }
            return StampFinder.findAll(in: image).compactMap { quad in
                guard let stamp = StampFinder.stampImage(from: image, quad: quad),
                      let stampData = stamp.jpegData(compressionQuality: 0.85) else { return nil }
                return (stampData, CropGeometry.screenCorners(from: quad))
            }
        }.value
        // The card may have been deleted, searched or given a stamp by hand meanwhile.
        guard !isDeleted, modelContext != nil, !stampsSearched else { return }
        stampsSearched = true
        for (index, (stampData, corners)) in found.enumerated() {
            let stamp = Stamp(imageData: stampData, order: index)
            stamp.screenCorners = corners
            attach(stamp)
        }
        modelContext?.saveReportingFailure()
    }

    /// Adds a stamp cut by hand on the cut-out screen.
    @MainActor
    func addStamp(_ cut: StampCutter.Cut, shape: StampShape, corners: [CGPoint]?, quarterTurns: Int) async {
        guard let data = await Stamp.encoded(cut, shape: shape) else { return }
        let stamp = Stamp(imageData: data, order: (sortedStamps.last?.order ?? -1) + 1)
        stamp.apply(cut, shape: shape, corners: corners, quarterTurns: quarterTurns)
        attach(stamp)
        stampsSearched = true
        modelContext?.saveReportingFailure()
    }

    /// Takes a stamp off the card and the Stamps page.
    @MainActor
    func removeStamp(_ stamp: Stamp) {
        stamps?.removeAll { $0 === stamp }
        let context = modelContext
        context?.delete(stamp)
        stampsSearched = true
        context?.saveReportingFailure()
    }

    @MainActor
    private func attach(_ stamp: Stamp) {
        modelContext?.insert(stamp)
        stamp.postcard = self
        if stamps == nil { stamps = [] }
        if !(stamps ?? []).contains(where: { $0 === stamp }) { stamps?.append(stamp) }
    }
}

/// Points are stored flat (x, y, x, y…) so the model keeps a plain, syncable type.
enum StampCorners {
    static func flattened(_ points: [CGPoint]) -> [Double] {
        points.flatMap { [Double($0.x), Double($0.y)] }
    }

    /// Three or more points, or nil.
    static func points(from values: [Double]) -> [CGPoint]? {
        guard values.count >= 6, values.count.isMultiple(of: 2) else { return nil }
        return stride(from: 0, to: values.count, by: 2).map { CGPoint(x: values[$0], y: values[$0 + 1]) }
    }

    /// Where stamps usually are: the top-right of the back (normalized, top-left origin).
    static let stampCorner = CGRect(x: 0.45, y: 0, width: 0.55, height: 0.6)

    /// The part of the back the cut-out screen shows: the stamp with room around it
    /// to adjust, or the top-right corner when there's no stamp yet. Normalized,
    /// top-left origin.
    static func window(around corners: [CGPoint]?) -> CGRect {
        guard let corners, !corners.isEmpty else { return stampCorner }
        let box = StampCutter.bounds(of: corners)
        let margin = max(box.width, box.height) * 0.9
        return box.insetBy(dx: -margin, dy: -margin).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    /// Corners in the whole back → corners inside `window` (both normalized).
    static func toWindow(_ corners: [CGPoint], _ window: CGRect) -> [CGPoint] {
        corners.map { CropGeometry.clamped(CGPoint(x: ($0.x - window.minX) / window.width, y: ($0.y - window.minY) / window.height)) }
    }

    /// Corners inside `window` → corners in the whole back.
    static func fromWindow(_ corners: [CGPoint], _ window: CGRect) -> [CGPoint] {
        corners.map { CGPoint(x: window.minX + $0.x * window.width, y: window.minY + $0.y * window.height) }
    }

    /// Whether two outlines (normalized points) cover the same spot: either one's
    /// centre falls inside the other's box.
    static func overlap(_ a: [CGPoint], _ b: [CGPoint]) -> Bool {
        let boxA = StampCutter.bounds(of: a), boxB = StampCutter.bounds(of: b)
        return boxA.contains(CGPoint(x: boxB.midX, y: boxB.midY)) || boxB.contains(CGPoint(x: boxA.midX, y: boxA.midY))
    }

    /// Where a stamp most likely is when nothing was found: the top-right of the
    /// back, so the handles start somewhere sensible.
    static let guess: [CGPoint] = [
        CGPoint(x: 0.76, y: 0.07), CGPoint(x: 0.93, y: 0.07), CGPoint(x: 0.93, y: 0.32), CGPoint(x: 0.76, y: 0.32),
    ]

    /// The guess moved left (then down) until it's clear of the stamps already cut.
    static func guess(avoiding others: [[CGPoint]]) -> [CGPoint] {
        for dy in [0, 0.3] as [CGFloat] {
            for dx in [0, -0.19, -0.38] as [CGFloat] {
                let moved = guess.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
                if !others.contains(where: { overlap(moved, $0) }) { return moved }
            }
        }
        return guess
    }
}
