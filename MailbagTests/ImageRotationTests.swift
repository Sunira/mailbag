import Testing
import UIKit
@testable import Mailbag

struct ImageRotationTests {
    private func image(width: CGFloat, height: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))  // left half red
            UIColor.blue.setFill()
            context.fill(CGRect(x: width / 2, y: 0, width: width / 2, height: height))
        }
    }

    @Test("A quarter turn swaps landscape and portrait", arguments: [1, -1, 3, 5])
    func quarterTurnSwapsSides(turns: Int) {
        let turned = ImageProcessing.rotated(image(width: 300, height: 200), quarterTurns: turns)
        #expect(turned.size == CGSize(width: 200, height: 300))
        #expect(ImageProcessing.isPortrait(turned))
    }

    @Test("Half and full turns keep the shape", arguments: [0, 2, 4, -2])
    func evenTurnsKeepShape(turns: Int) {
        let turned = ImageProcessing.rotated(image(width: 300, height: 200), quarterTurns: turns)
        #expect(turned.size == CGSize(width: 300, height: 200))
    }

    @Test("Clockwise puts the left edge on top")
    func clockwiseDirection() throws {
        let turned = ImageProcessing.rotated(image(width: 300, height: 200), quarterTurns: 1)
        let cg = try #require(turned.cgImage)
        let context = try #require(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                            space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        // Sample a pixel near the top of the turned image: it should be red (old left edge).
        let top = try #require(cg.cropping(to: CGRect(x: cg.width / 2, y: 5, width: 1, height: 1)))
        context.draw(top, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let pixel = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        #expect(pixel[0] > 200 && pixel[2] < 50)
    }
}
