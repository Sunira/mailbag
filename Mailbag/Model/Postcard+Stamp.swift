import SwiftUI

/// The stamp cut from a card's back: finding it, replacing it and removing it.
extension Postcard {
    var hasStamp: Bool { stampImageData != nil }

    /// Where the stamp sits on the back, as screen corners (top-left origin,
    /// top-left / top-right / bottom-right / bottom-left), if known.
    var stampScreenCorners: [CGPoint]? {
        get { StampCorners.points(from: stampCorners) }
        set { stampCorners = newValue.map(StampCorners.flattened) ?? [] }
    }

    /// Searches the back for a stamp and keeps it if one turns up. Runs once per
    /// card; a removed stamp or a back without one isn't searched again.
    /// - Parameter back: the back image when it's already in memory (just scanned).
    @MainActor
    func findStamp(in back: UIImage? = nil) async {
        guard !stampChecked else { return }
        let data = back == nil ? backImageData : nil
        let found = await Task.detached(priority: .utility) { () -> (Data, [CGPoint])? in
            guard let image = back ?? data.flatMap(UIImage.init(data:)),
                  let quad = StampFinder.find(in: image),
                  let stamp = StampFinder.stampImage(from: image, quad: quad),
                  let stampData = stamp.jpegData(compressionQuality: 0.85) else { return nil }
            return (stampData, CropGeometry.screenCorners(from: quad))
        }.value
        // The card may have been searched (or its stamp cut by hand) meanwhile.
        guard !stampChecked else { return }
        stampChecked = true
        if let found {
            stampImageData = found.0
            stampScreenCorners = found.1
        }
    }

    /// Uses a stamp cut by hand on the cut-out screen.
    @MainActor
    func setStamp(_ image: UIImage, corners: [CGPoint]?) async {
        let data = await Task.detached(priority: .userInitiated) {
            ImageProcessing.normalized(image, maxDimension: 600).jpegData(compressionQuality: 0.85)
        }.value
        guard let data else { return }
        stampImageData = data
        stampScreenCorners = corners
        stampChecked = true
    }

    /// Takes the stamp off the Stamps page. It stays off: the back isn't searched again.
    @MainActor
    func removeStamp() {
        stampImageData = nil
        stampCorners = []
        stampChecked = true
    }
}

/// Stamp corners are stored flat (x, y, x, y…) so the model keeps a plain, syncable type.
enum StampCorners {
    static func flattened(_ points: [CGPoint]) -> [Double] {
        points.flatMap { [Double($0.x), Double($0.y)] }
    }

    static func points(from values: [Double]) -> [CGPoint]? {
        guard values.count == 8 else { return nil }
        return stride(from: 0, to: 8, by: 2).map { CGPoint(x: values[$0], y: values[$0 + 1]) }
    }

    /// The part of the back the cut-out screen shows: the stamp with room around it
    /// to adjust, or the top-right corner when there's no stamp yet. Normalized,
    /// top-left origin.
    static func window(around corners: [CGPoint]?) -> CGRect {
        guard let corners, !corners.isEmpty else {
            return CGRect(x: 0.5, y: 0, width: 0.5, height: 0.55)
        }
        let xs = corners.map(\.x), ys = corners.map(\.y)
        let box = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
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

    /// Where a stamp most likely is when nothing was found: inset in the top-right
    /// of the window, so the handles start somewhere sensible.
    static let guessInWindow: [CGPoint] = [
        CGPoint(x: 0.55, y: 0.12), CGPoint(x: 0.88, y: 0.12), CGPoint(x: 0.88, y: 0.6), CGPoint(x: 0.55, y: 0.6),
    ]
}
