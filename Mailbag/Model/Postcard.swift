import Foundation
import SwiftData
import UIKit

enum PostcardDirection: String, Codable, CaseIterable, Hashable, Sendable {
    case received
    case sent

    var title: String {
        switch self {
        case .received: "Received"
        case .sent: "Sent"
        }
    }
}

/// One physical postcard: both scans plus what we read (or the user typed) from it.
///
/// Every stored property has a default so the store can later be synced with
/// CloudKit (`ModelConfiguration(cloudKitDatabase: .automatic)`) without a migration.
@Model
final class Postcard {
    var postcrossingID: String = ""
    var country: String = ""
    /// Date received for incoming cards, date sent for outgoing ones.
    var date: Date = Date.now
    var message: String = ""
    var directionRaw: String = PostcardDirection.received.rawValue
    /// Received cards: registered on Postcrossing. Sent cards: registered as arrived by the recipient.
    var isRegistered: Bool = false
    var createdAt: Date = Date.now

    @Attribute(.externalStorage) var frontImageData: Data?
    @Attribute(.externalStorage) var backImageData: Data?
    /// Small JPEG for the collection grid so scrolling never decodes full scans.
    var thumbnailData: Data?
    /// Bumped whenever a scan is rotated, so open screens know to reload the images.
    var imageRevision: Int = 0

    /// The stamp cut from the back, for the Stamps page (see `StampFinder`).
    @Attribute(.externalStorage) var stampImageData: Data?
    /// Where the stamp sits on the back: the cut-out handles (four corners, or three
    /// for a triangle), normalized with the origin at the top-left (as on screen),
    /// flattened x, y, x, y… Empty when unknown, e.g. after the back was rotated or cropped.
    var stampCorners: [Double] = []
    /// True once the back has been searched for a stamp (or the stamp was removed),
    /// so cards aren't searched again every time the Stamps page opens.
    var stampChecked: Bool = false
    /// `StampShape` raw value: the outline the stamp was cut along.
    var stampShapeRaw: String = StampShape.rectangle.rawValue
    /// Quarter turns (clockwise) applied after cutting, so a stamp stuck on sideways stands upright.
    var stampTurns: Int = 0
    /// The stamp's outline within its own image for triangles and diamonds
    /// (normalized, flattened x, y…); empty for rectangles and round stamps.
    var stampOutlinePoints: [Double] = []

    var direction: PostcardDirection {
        get { PostcardDirection(rawValue: directionRaw) ?? .received }
        set { directionRaw = newValue.rawValue }
    }

    init(
        postcrossingID: String,
        country: String,
        date: Date,
        message: String,
        direction: PostcardDirection,
        frontImageData: Data?,
        backImageData: Data?,
        thumbnailData: Data?
    ) {
        self.postcrossingID = postcrossingID
        self.country = country
        self.date = date
        self.message = message
        self.directionRaw = direction.rawValue
        self.frontImageData = frontImageData
        self.backImageData = backImageData
        self.thumbnailData = thumbnailData
        self.createdAt = .now
    }
}

enum PostcardSide: String, CaseIterable, Hashable, Sendable, Identifiable {
    case front, back

    var id: Self { self }

    var title: String {
        switch self {
        case .front: "Front"
        case .back: "Back"
        }
    }
}

extension Postcard {
    func imageData(for side: PostcardSide) -> Data? {
        switch side {
        case .front: frontImageData
        case .back: backImageData
        }
    }

    /// Rotates one side's stored scan (positive = clockwise) and, for the front,
    /// regenerates the grid thumbnail. The image work runs off the main actor.
    @MainActor
    func rotate(_ side: PostcardSide, quarterTurns: Int) async {
        guard ((quarterTurns % 4) + 4) % 4 != 0, let data = imageData(for: side) else { return }
        let maxEdge = ScanSize.current.longEdge

        let (stored, thumbnail) = await Task.detached(priority: .userInitiated) { () -> (Data?, Data?) in
            guard let image = UIImage(data: data) else { return (nil, nil) }
            let turned = ImageProcessing.rotated(image, quarterTurns: quarterTurns)
            return (
                ImageProcessing.storageData(for: turned, maxDimension: maxEdge),
                side == .front ? ImageProcessing.thumbnailData(for: turned) : nil
            )
        }.value

        store(stored, thumbnail: thumbnail, for: side)
        if side == .back { stampCorners = [] }
    }

    /// Replaces one side's scan outright (e.g. after a manual crop).
    @MainActor
    func replaceImage(_ side: PostcardSide, with image: UIImage) async {
        let maxEdge = ScanSize.current.longEdge
        let (stored, thumbnail) = await Task.detached(priority: .userInitiated) { () -> (Data?, Data?) in
            (ImageProcessing.storageData(for: image, maxDimension: maxEdge), side == .front ? ImageProcessing.thumbnailData(for: image) : nil)
        }.value
        store(stored, thumbnail: thumbnail, for: side)
        if side == .back { stampCorners = [] }
    }

    /// Swaps in already-encoded data for one side (used when shrinking saved cards).
    /// The grid thumbnail is small already, so it's left alone.
    @MainActor
    func setImageData(_ data: Data, for side: PostcardSide) {
        store(data, thumbnail: nil, for: side)
    }

    @MainActor
    private func store(_ stored: Data?, thumbnail: Data?, for side: PostcardSide) {
        guard let stored else { return }
        switch side {
        case .front:
            frontImageData = stored
            if let thumbnail { thumbnailData = thumbnail }
        case .back:
            backImageData = stored
        }
        imageRevision += 1
    }
}
