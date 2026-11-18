import SwiftUI
import UIKit

// MARK: - Airmail stripe (the signature motif)

/// Red / paper / blue / paper diagonal bands, like an airmail envelope's edge.
struct AirmailStripe: View {
    var paper: Color = Palette.paper

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(paper))
            let period: CGFloat = 36
            let bands: [(offset: CGFloat, color: Color)] = [(0, Palette.airmailRed), (18, Palette.airmailBlue)]
            var x = -size.height - period
            while x < size.width + size.height {
                for band in bands {
                    let x0 = x + band.offset
                    var path = Path()
                    path.move(to: CGPoint(x: x0, y: size.height))
                    path.addLine(to: CGPoint(x: x0 + 12, y: size.height))
                    path.addLine(to: CGPoint(x: x0 + 12 + size.height, y: 0))
                    path.addLine(to: CGPoint(x: x0 + size.height, y: 0))
                    path.closeSubpath()
                    context.fill(path, with: .color(band.color))
                }
                x += period
            }
        }
        .accessibilityHidden(true)
    }
}

/// Wraps content in an airmail-striped border.
struct AirmailFrame<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .background(Palette.card)
            .clipShape(RoundedRectangle(cornerRadius: 2))
            .padding(6)
            .background(AirmailStripe(paper: Palette.card))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .shadow(color: Palette.ink.opacity(0.18), radius: 10, y: 8)
    }
}

// MARK: - Postcard imagery

/// A scan cropped to a postcard tile (grid and review thumbnails):
/// 3:2 for landscape cards, 2:3 for portrait ones.
struct PostcardTileImage: View {
    let image: UIImage?

    private var aspectRatio: CGFloat {
        guard let image else { return 3 / 2 }
        return ImageProcessing.isPortrait(image) ? 2 / 3 : 3 / 2
    }

    var body: some View {
        Color.clear
            .aspectRatio(aspectRatio, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Palette.hairline
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 2))
            .printBorder(width: image == nil ? 0 : 3)
    }
}

/// A whole scan at its own aspect ratio (portrait cards stay portrait).
struct PostcardFullImage: View {
    let image: UIImage?
    /// Caps the height. The width is capped to match, so the view hugs the image
    /// (a bare `.frame(maxHeight:)` leaves a portrait scan in a full-width box).
    var maxHeight: CGFloat? = nil

    private static let printBorderWidth: CGFloat = 5

    var body: some View {
        if let image, image.size.width > 0, image.size.height > 0 {
            let ratio = image.size.width / image.size.height
            Image(uiImage: image)
                .resizable()
                .aspectRatio(ratio, contentMode: .fit)
                .frame(maxWidth: maxHeight.map { max(0, $0 - 2 * Self.printBorderWidth) * ratio })
                .clipShape(RoundedRectangle(cornerRadius: 2))
                .printBorder(width: Self.printBorderWidth)
        } else {
            RoundedRectangle(cornerRadius: 4)
                .fill(Palette.card)
                .aspectRatio(3 / 2, contentMode: .fit)
                .frame(maxHeight: maxHeight)
                .overlay {
                    Text("No scan of this side yet")
                        .mailbagFont(.caption)
                        .foregroundStyle(Palette.inkMuted)
                }
        }
    }
}

// MARK: - Text helpers

/// Small uppercase DM Mono label ("POSTCARD ID", "REVIEW").
struct MonoLabel: View {
    let text: String
    var color: Color = Palette.inkMuted

    init(_ text: String, color: Color = Palette.inkMuted) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text.uppercased())
            .mailbagFont(.mono)
            .tracking(1.6)
            .foregroundStyle(color)
    }
}

// MARK: - Buttons

struct PrimaryButtonStyle: ButtonStyle {
    var fill: Color = Palette.airmailRed
    var foreground: Color = .white

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .mailbagFont(.button)
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: 56)
            .padding(.horizontal, 16)
            .background(Capsule().fill(fill))
            .shadow(color: fill.opacity(configuration.isPressed ? 0 : 0.35), radius: 12, y: 8)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

struct OutlineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .mailbagFont(.button)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(Palette.ink)
            .frame(maxWidth: .infinity, minHeight: 56)
            .padding(.horizontal, 12)
            .background(Capsule().fill(configuration.isPressed ? Palette.hairline : .clear))
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: 1.5))
            .contentShape(Capsule())
    }
}

struct CircleIconButton: View {
    let systemName: String
    let accessibilityLabel: String
    /// Size of the drawn circle. The tap target stays 44pt however small it's drawn.
    var visualSize: CGFloat = 44
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17 * visualSize / 44, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: visualSize, height: visualSize)
                .overlay(Circle().strokeBorder(Palette.ink, lineWidth: 1.5))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}

/// Capsule filter/segment buttons ("Received · Sent · Travelling").
struct PillPicker<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String

    var body: some View {
        HStack(spacing: 8) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button {
                    selection = option
                } label: {
                    Text(title(option))
                        .mailbagFont(.label)
                        .lineLimit(1)
                        .foregroundStyle(isSelected ? Palette.paper : Palette.ink)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(isSelected ? Palette.ink : .clear))
                        .overlay(Capsule().strokeBorder(isSelected ? .clear : Palette.rule, lineWidth: 1.5))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .id(option)  // lets a scrolling pill row bring the selection into view
            }
        }
        .animation(.snappy(duration: 0.2), value: selection)
    }
}

// MARK: - Form field chrome

private struct FieldChrome: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.rule.opacity(0.8), lineWidth: 1))
    }
}

extension View {
    func fieldChrome() -> some View { modifier(FieldChrome()) }
}

// MARK: - Rotation

/// A 44pt "rotate a quarter turn clockwise" button for one side of a card.
/// Long-press for counterclockwise.
struct RotateButton: View {
    let side: PostcardSide
    var action: (_ quarterTurns: Int) -> Void

    var body: some View {
        Button {
            action(1)
        } label: {
            Image(systemName: "rotate.right")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.airmailBlue)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Rotate left", systemImage: "rotate.left") { action(-1) }
            Button("Rotate right", systemImage: "rotate.right") { action(1) }
        }
        .accessibilityLabel("Rotate the \(side.title.lowercased())")
        .accessibilityHint("Turns it a quarter turn clockwise")
        .accessibilityAction(named: "Rotate left") { action(-1) }
    }
}

// MARK: - Print border

private struct PrintBorder: ViewModifier {
    let width: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(width)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.white))
            // A faint edge so the white still reads against the paper background.
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.hairline.opacity(0.9), lineWidth: 0.5))
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}

extension View {
    /// A thin white edge around a postcard image, like a photo print's border.
    func printBorder(width: CGFloat) -> some View {
        modifier(PrintBorder(width: width))
    }
}

/// A 44pt "crop this side" button.
struct CropButton: View {
    let side: PostcardSide
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "crop")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.airmailBlue)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Crop the \(side.title.lowercased())")
    }
}

/// A large in-memory image drawn small: a downscaled copy is made off the main
/// actor, so a strip of full-size pages never decodes every one at full size.
struct ThumbnailImage: View {
    let image: UIImage
    var contentMode: ContentMode = .fit
    /// Long edge of the thumbnail, in pixels.
    var maxPixels: CGFloat = 480
    @State private var thumbnail: UIImage?

    var body: some View {
        Group {
            if let thumbnail {
                Image(uiImage: thumbnail).resizable()
            } else {
                Palette.card
            }
        }
        .aspectRatio(image.size, contentMode: contentMode)
        .task(id: ObjectIdentifier(image)) {
            let longest = max(image.size.width, image.size.height)
            let scale = longest > 0 ? min(1, maxPixels / longest) : 1
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            thumbnail = await image.byPreparingThumbnail(ofSize: size) ?? image
        }
    }
}
