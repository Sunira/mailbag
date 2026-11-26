import SwiftUI
import UIKit
import CoreText

// MARK: - Palette

enum Palette {
    static let paper = Color(hex: 0xF6F1E7)
    static let card = Color(hex: 0xFFFDF7)
    static let ink = Color(hex: 0x1F2A44)
    static let inkMuted = Color(hex: 0x5B6275)
    static let rule = Color(hex: 0xCFC6B4)
    static let hairline = Color(hex: 0xE2D9C6)
    static let airmailRed = Color(hex: 0xC8453A)
    static let airmailBlue = Color(hex: 0x2F5DA8)
    static let night = Color(hex: 0x141B2E)
    static let success = Color(hex: 0x2E7A57)
    /// Soft greyed pastels for small info tiles (a pen pal's last letters).
    static let mistBlue = Color(hex: 0xE2E7EF)
    static let mistRose = Color(hex: 0xEFE5E2)
    static let mistGray = Color(hex: 0xE6E4E0)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

// MARK: - Typography

/// The faces from the design:
/// - Fraunces (Soft 100, Wonk on) for display and "handwritten" text
/// - Instrument Sans for interface text
/// - DM Mono for postal data (IDs, dates, step labels)
/// - Lora for a card's transcribed message on the Postcard screen
///
/// Fraunces' default instance is 9pt Black, so it has to be built with explicit
/// variation axes; `Font.custom` can't set SOFT/WONK. Every style still scales
/// with Dynamic Type through `UIFontMetrics`.
enum MailbagTextStyle {
    case wordmark, title, titleItalic, hint, cardTitle, handwriting, message
    case body, button, label, caption
    case mono, monoLarge

    fileprivate var spec: Spec {
        switch self {
        case .wordmark:    Spec(face: .fraunces(italic: true), size: 52, weight: 600, textStyle: .largeTitle)
        case .title:       Spec(face: .fraunces(italic: false), size: 34, weight: 500, textStyle: .title1)
        case .titleItalic: Spec(face: .fraunces(italic: true), size: 34, weight: 500, textStyle: .title1)
        case .hint:        Spec(face: .fraunces(italic: true), size: 22, weight: 400, textStyle: .title3)
        case .cardTitle:   Spec(face: .fraunces(italic: false), size: 18, weight: 500, textStyle: .headline)
        case .handwriting: Spec(face: .fraunces(italic: true), size: 17, weight: 400, textStyle: .body)
        case .message:     Spec(face: .lora(italic: true), size: 16, weight: 400, textStyle: .body)
        case .body:        Spec(face: .instrumentSans, size: 16, weight: 400, textStyle: .body)
        case .button:      Spec(face: .instrumentSans, size: 17, weight: 600, textStyle: .headline)
        case .label:       Spec(face: .instrumentSans, size: 15, weight: 500, textStyle: .subheadline)
        case .caption:     Spec(face: .instrumentSans, size: 13, weight: 400, textStyle: .footnote)
        case .mono:        Spec(face: .dmMono, size: 12, weight: 400, textStyle: .caption1)
        case .monoLarge:   Spec(face: .dmMono, size: 16, weight: 400, textStyle: .body)
        }
    }

    /// - Parameter scale: shrinks or grows the style (the collapsing Mailbag header uses it).
    ///   Fraunces' optical size follows the resulting point size.
    @MainActor
    func font(for dynamicTypeSize: DynamicTypeSize, scale: CGFloat = 1) -> Font {
        let spec = self.spec
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        let size = UIFontMetrics(forTextStyle: spec.textStyle).scaledValue(for: spec.size, compatibleWith: traits) * scale

        let ctFont: CTFont
        switch spec.face {
        case .fraunces(let italic):
            ctFont = VariableFont.make(
                italic ? FontFiles.frauncesItalic : FontFiles.frauncesRoman,
                size: size,
                axes: [
                    "wght": spec.weight,
                    "opsz": min(144, max(9, Double(size))),  // optical size tracks point size
                    "SOFT": 100,
                    "WONK": 1,
                ],
                fallbackDesign: .serif
            )
        case .instrumentSans:
            ctFont = VariableFont.make(
                FontFiles.instrumentSans,
                size: size,
                axes: ["wght": spec.weight, "wdth": 100],
                fallbackDesign: .default
            )
        case .dmMono:
            ctFont = VariableFont.make(FontFiles.dmMono, size: size, axes: [:], fallbackDesign: .monospaced)
        case .lora(let italic):
            ctFont = VariableFont.make(
                italic ? FontFiles.loraItalic : FontFiles.loraRoman,
                size: size,
                axes: ["wght": spec.weight],
                fallbackDesign: .serif
            )
        }
        return Font(ctFont)
    }
}

private struct Spec {
    enum Face { case fraunces(italic: Bool), instrumentSans, dmMono, lora(italic: Bool) }
    let face: Face
    let size: CGFloat
    let weight: Double
    let textStyle: UIFont.TextStyle
}

@MainActor
private enum FontFiles {
    static let frauncesRoman = load("Fraunces-Variable")
    static let frauncesItalic = load("Fraunces-Italic-Variable")
    static let instrumentSans = load("InstrumentSans-Variable")
    static let dmMono = load("DMMono-Regular")
    static let loraRoman = load("Lora-Variable")
    static let loraItalic = load("Lora-Italic-Variable")

    private static func load(_ name: String) -> CTFontDescriptor? {
        guard
            let url = Bundle.main.url(forResource: name, withExtension: "ttf"),
            let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor]
        else {
            assertionFailure("Missing bundled font \(name).ttf")
            return nil
        }
        return descriptors.first
    }
}

private enum VariableFont {
    static func make(
        _ base: CTFontDescriptor?,
        size: CGFloat,
        axes: [String: Double],
        fallbackDesign: UIFontDescriptor.SystemDesign
    ) -> CTFont {
        guard let base else {
            let system = UIFont.systemFont(ofSize: size).fontDescriptor
            let descriptor = system.withDesign(fallbackDesign) ?? system
            return UIFont(descriptor: descriptor, size: size) as CTFont
        }
        guard !axes.isEmpty else { return CTFontCreateWithFontDescriptor(base, size, nil) }

        var variations: [NSNumber: NSNumber] = [:]
        for (tag, value) in axes {
            variations[NSNumber(value: fourCharCode(tag))] = NSNumber(value: value)
        }
        let attributes = [kCTFontVariationAttribute as String: variations] as CFDictionary
        let descriptor = CTFontDescriptorCreateCopyWithAttributes(base, attributes)
        return CTFontCreateWithFontDescriptor(descriptor, size, nil)
    }

    private static func fourCharCode(_ tag: String) -> UInt32 {
        tag.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }
}

private struct MailbagFontModifier: ViewModifier {
    let style: MailbagTextStyle
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        content.font(style.font(for: dynamicTypeSize))
    }
}

extension View {
    /// Applies one of the Mailbag text styles; re-renders when Dynamic Type changes.
    func mailbagFont(_ style: MailbagTextStyle) -> some View {
        modifier(MailbagFontModifier(style: style))
    }
}
