import UIKit

/// Draws the front and back of a card into one shareable image: both scans on Paper,
/// with an optional DM Mono caption line (where it's from, the date, the ID).
enum CardExport {
    enum Arrangement: Equatable {
        case stacked, sideBySide
    }

    struct Layout: Equatable {
        var canvas: CGSize
        var front: CGRect
        var back: CGRect
        var caption: CGRect?
    }

    struct Caption: Sendable {
        var leading: String
        var trailing: String
    }

    /// The long edge of the shared side (width when stacked, height side by side).
    static let maxEdge: CGFloat = 2400

    /// Portrait cards sit side by side so the image doesn't get very tall; landscape ones stack.
    static func arrangement(front: CGSize, back: CGSize) -> Arrangement {
        front.height > front.width ? .sideBySide : .stacked
    }

    static func layout(front: CGSize, back: CGSize, hasCaption: Bool) -> Layout {
        guard front.width > 0, front.height > 0, back.width > 0, back.height > 0 else {
            return Layout(canvas: .zero, front: .zero, back: .zero, caption: nil)
        }
        switch arrangement(front: front, back: back) {
        case .stacked:
            let width = min(maxEdge, max(front.width, back.width)).rounded()
            let unit = width / 100
            let margin = (unit * 5).rounded()
            let gap = (unit * 3).rounded()
            let frontHeight = (front.height * width / front.width).rounded()
            let backHeight = (back.height * width / back.width).rounded()
            let frontRect = CGRect(x: margin, y: margin, width: width, height: frontHeight)
            let backRect = CGRect(x: margin, y: frontRect.maxY + gap, width: width, height: backHeight)
            let captionRect = hasCaption ? CGRect(x: margin, y: backRect.maxY + gap, width: width, height: (unit * 3).rounded()) : nil
            let bottom = (captionRect?.maxY ?? backRect.maxY) + margin
            return Layout(canvas: CGSize(width: width + margin * 2, height: bottom), front: frontRect, back: backRect, caption: captionRect)
        case .sideBySide:
            let height = min(maxEdge, max(front.height, back.height)).rounded()
            let frontWidth = (front.width * height / front.height).rounded()
            let backWidth = (back.width * height / back.height).rounded()
            let unit = (frontWidth + backWidth) / 100
            let margin = (unit * 5).rounded()
            let gap = (unit * 3).rounded()
            let frontRect = CGRect(x: margin, y: margin, width: frontWidth, height: height)
            let backRect = CGRect(x: frontRect.maxX + gap, y: margin, width: backWidth, height: height)
            let captionRect = hasCaption ? CGRect(x: margin, y: frontRect.maxY + gap, width: backRect.maxX - margin, height: (unit * 3).rounded()) : nil
            let bottom = (captionRect?.maxY ?? frontRect.maxY) + margin
            return Layout(canvas: CGSize(width: backRect.maxX + margin, height: bottom), front: frontRect, back: backRect, caption: captionRect)
        }
    }

    static func combined(front: UIImage, back: UIImage, caption: Caption?) -> UIImage {
        let layout = layout(front: front.size, back: back.size, hasCaption: caption != nil)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: layout.canvas, format: format).image { context in
            paper.setFill()
            context.fill(CGRect(origin: .zero, size: layout.canvas))
            front.draw(in: layout.front)
            back.draw(in: layout.back)

            // A hairline keeps a pale back scan from melting into the Paper.
            hairline.setStroke()
            let line = max(1, (layout.canvas.width / 1000).rounded())
            context.cgContext.setLineWidth(line)
            for rect in [layout.front, layout.back] {
                context.stroke(rect.insetBy(dx: -line / 2, dy: -line / 2))
            }

            if let caption, let rect = layout.caption {
                draw(caption, in: rect)
            }
        }
    }

    private static let paper = UIColor(red: 0xF6 / 255, green: 0xF1 / 255, blue: 0xE7 / 255, alpha: 1)
    private static let hairline = UIColor(red: 0xE2 / 255, green: 0xD9 / 255, blue: 0xC6 / 255, alpha: 1)
    private static let inkMuted = UIColor(red: 0x5B / 255, green: 0x62 / 255, blue: 0x75 / 255, alpha: 1)

    private static func draw(_ caption: Caption, in rect: CGRect) {
        let size = rect.height * 0.62
        let font = UIFont(name: "DMMono-Regular", size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: inkMuted,
            .kern: size * 0.13,
        ]
        let leading = NSAttributedString(string: caption.leading.uppercased(), attributes: attributes)
        let trailing = NSAttributedString(string: caption.trailing.uppercased(), attributes: attributes)
        let y = rect.midY - font.lineHeight / 2
        leading.draw(at: CGPoint(x: rect.minX, y: y))
        let trailingWidth = trailing.size().width
        trailing.draw(at: CGPoint(x: rect.maxX - trailingWidth, y: y))
    }
}
