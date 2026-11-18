import UIKit

enum ImageProcessing {
    /// Redraws an image upright (orientation `.up`) at scale 1, capped at `maxDimension`.
    /// Vision and Photos both behave predictably with images normalized this way.
    static func normalized(_ image: UIImage, maxDimension: CGFloat = 3200) -> UIImage {
        let longest = max(image.size.width, image.size.height)
        guard longest > 0 else { return image }
        let scale = min(1, maxDimension / longest)
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    /// Turns an image a quarter turn at a time (positive = clockwise), keeping it `.up`.
    static func rotated(_ image: UIImage, quarterTurns: Int) -> UIImage {
        let turns = ((quarterTurns % 4) + 4) % 4
        guard turns != 0 else { return image }
        let swapsSides = turns % 2 == 1
        let size = swapsSides ? CGSize(width: image.size.height, height: image.size.width) : image.size

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = image.scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            cg.translateBy(x: size.width / 2, y: size.height / 2)
            cg.rotate(by: CGFloat(turns) * .pi / 2)  // UIKit's y axis points down, so positive is clockwise
            image.draw(in: CGRect(
                x: -image.size.width / 2, y: -image.size.height / 2,
                width: image.size.width, height: image.size.height
            ))
        }
    }

    static func isPortrait(_ image: UIImage) -> Bool {
        image.size.height > image.size.width
    }

    static let storageQuality: CGFloat = 0.9

    /// JPEG for saving, capped at the user's chosen scan size (see `ScanSize`).
    static func storageData(for image: UIImage, maxDimension: CGFloat) -> Data? {
        normalized(image, maxDimension: maxDimension).jpegData(compressionQuality: storageQuality)
    }

    /// Re-encodes as JPEG and returns an image backed by that data, so a letter page
    /// waiting in memory costs a megabyte or two instead of a ~30 MB decoded bitmap.
    /// Pages of a long letter are held this way until they're saved.
    static func compacted(_ image: UIImage, quality: CGFloat = 0.95) -> UIImage {
        guard let data = image.jpegData(compressionQuality: quality), let compact = UIImage(data: data) else { return image }
        return compact
    }

    static func thumbnailData(for image: UIImage) -> Data? {
        normalized(image, maxDimension: 640).jpegData(compressionQuality: 0.8)
    }
}
