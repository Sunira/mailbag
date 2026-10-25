import Foundation
import Testing
import UIKit
@testable import Mailbag

struct ScanSizeTests {
    private func jpeg(width: CGFloat, height: CGFloat) -> Data {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }.jpegData(compressionQuality: 0.9)!
    }

    private func pixelSize(_ data: Data) -> CGSize {
        let image = UIImage(data: data)!
        return CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
    }

    @Test("Sizes never go below 1280 or above 3200")
    func bounds() {
        #expect(ScanSize.allCases.map(\.longEdge).min() == 1280)
        #expect(ScanSize.allCases.map(\.longEdge).max() == 3200)
    }

    @Test("Saving caps the long edge", arguments: ScanSize.allCases)
    func savingCaps(size: ScanSize) throws {
        let image = UIImage(data: jpeg(width: 4000, height: 2500))!
        let data = try #require(ImageProcessing.storageData(for: image, maxDimension: size.longEdge))
        #expect(max(pixelSize(data).width, pixelSize(data).height) <= size.longEdge)
    }

    @Test("Shrinking saved data works and skips scans that are already small")
    func downsizing() throws {
        let big = jpeg(width: 3200, height: 2000)
        let smaller = try #require(ImageProcessing.downsizedData(big, maxDimension: 1280))
        #expect(max(pixelSize(smaller).width, pixelSize(smaller).height) <= 1280)
        #expect(ImageProcessing.downsizedData(jpeg(width: 1200, height: 800), maxDimension: 1280) == nil)
    }
}
