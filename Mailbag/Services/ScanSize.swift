import Foundation
import ImageIO
import UIKit

/// How large each side of a card is saved. Scanning and reading always use the
/// full-resolution image; this only decides what's kept on the phone.
enum ScanSize: String, CaseIterable, Identifiable, Sendable {
    case small, medium, large

    var id: Self { self }

    var title: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        }
    }

    /// Long edge in pixels. Small never goes below 1280, which keeps handwriting sharp on screen.
    var longEdge: CGFloat {
        switch self {
        case .small: 1280
        case .medium: 2200
        case .large: 3200
        }
    }

    /// Rough size of one card, both sides, as JPEGs. Real cards vary with how busy the picture is.
    var approximatePerCard: String {
        switch self {
        case .small: "about 0.8 MB"
        case .medium: "about 2 MB"
        case .large: "about 4 MB"
        }
    }

    var summary: String {
        switch self {
        case .small: "Saves the most space. Sharp on your phone’s screen, but soft if you zoom far in or print."
        case .medium: "A good balance: crisp when zoomed and fine for small prints."
        case .large: "Keeps every detail, like stamps and postmarks up close. Best for printing."
        }
    }

    static let defaultSize: ScanSize = .large

    /// The user's choice (UserDefaults is safe to read from any thread).
    static var current: ScanSize {
        UserDefaults.standard.string(forKey: AppSettings.scanSize).flatMap(ScanSize.init(rawValue:)) ?? defaultSize
    }
}

extension ImageProcessing {
    /// Re-encodes stored JPEG data at a smaller long edge, or returns nil if it's
    /// already that size or smaller. Reads the pixel size and downsamples with
    /// ImageIO, so it never decodes the full-size image.
    static func downsizedData(_ data: Data, maxDimension: CGFloat) -> Data? {
        guard
            let source = CGImageSourceCreateWithData(data as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
            let height = properties[kCGImagePropertyPixelHeight] as? CGFloat,
            max(width, height) > maxDimension + 1
        else { return nil }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxDimension),
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cgImage).jpegData(compressionQuality: storageQuality)
    }
}

/// How much space Mailbag's saved cards take. Adds up file sizes in the app's data
/// folder (where SwiftData keeps the database and the scans) rather than loading images.
enum StorageMeter {
    static func bytesUsed() async -> Int64 {
        await Task.detached(priority: .utility) { totalSize(of: URL.applicationSupportDirectory) }.value
    }

    /// Synchronous on purpose: directory enumerators can't be iterated in async code.
    static func totalSize(of folder: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isRegularFileKey]
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys)) else { return 0 }
        var total: Int64 = 0
        while let url = files.nextObject() as? URL {
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }
        return total
    }
}
