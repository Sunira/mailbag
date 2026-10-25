import Foundation
import Testing
import UIKit
@testable import Mailbag

struct CardExportTests {
    @Test("Landscape cards stack, portrait cards sit side by side")
    func arrangement() {
        #expect(CardExport.arrangement(front: CGSize(width: 1500, height: 1000), back: CGSize(width: 1500, height: 1000)) == .stacked)
        #expect(CardExport.arrangement(front: CGSize(width: 1000, height: 1500), back: CGSize(width: 1500, height: 1000)) == .sideBySide)
    }

    @Test("Stacked: both sides share one width and the caption sits under the back")
    func stacked() throws {
        let layout = CardExport.layout(front: CGSize(width: 3000, height: 2000), back: CGSize(width: 1500, height: 1000), hasCaption: true)
        #expect(layout.front.width == CardExport.maxEdge)
        #expect(layout.back.width == layout.front.width)
        #expect(layout.back.minY > layout.front.maxY)
        let caption = try #require(layout.caption)
        #expect(caption.minY > layout.back.maxY)
        #expect(layout.canvas.height > caption.maxY)
        #expect(layout.canvas.width == layout.front.maxX + layout.front.minX)
    }

    @Test("Side by side: both sides share one height")
    func sideBySide() {
        let layout = CardExport.layout(front: CGSize(width: 1000, height: 1500), back: CGSize(width: 1500, height: 1000), hasCaption: false)
        #expect(layout.front.height == 1500)
        #expect(layout.back.height == 1500)
        #expect(layout.back.minX > layout.front.maxX)
        #expect(layout.caption == nil)
    }

    @Test("The rendered image matches the layout")
    func rendered() {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let card = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 400), format: format).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 600, height: 400))
        }
        let image = CardExport.combined(front: card, back: card, caption: .init(leading: "From Finland", trailing: "FI-1"))
        let layout = CardExport.layout(front: card.size, back: card.size, hasCaption: true)
        #expect(image.size == layout.canvas)
    }
}
