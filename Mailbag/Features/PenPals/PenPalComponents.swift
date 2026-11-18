import SwiftUI

/// The little dashed "stamp" with a pen pal's country code, slightly crooked.
struct CountryStamp: View {
    let country: String
    var tilt: Double = -4

    private var code: String { CountryCode.code(for: country) ?? "··" }

    var body: some View {
        Text(code)
            .mailbagFont(.mono)
            .tracking(1)
            .foregroundStyle(Palette.ink)
            .frame(width: 44, height: 52)
            .background(Palette.card)
            .overlay(Rectangle().strokeBorder(Palette.rule, style: StrokeStyle(lineWidth: 2, dash: [4, 3])))
            .rotationEffect(.degrees(tilt))
            .accessibilityHidden(true)
    }

    /// A steady tilt per name, so each pen pal's stamp sits the same way every time.
    static func tilt(for name: String) -> Double {
        let tilts: [Double] = [-4, 3, -2, 5, -5, 2]
        let sum = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return tilts[sum % tilts.count]
    }
}

/// A small capsule label: "Reply" in airmail red, "Day 14" in airmail blue.
struct StatusBadge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text.uppercased())
            .mailbagFont(.mono)
            .tracking(1.2)
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .overlay(Capsule().strokeBorder(color, lineWidth: 1.5))
            .fixedSize()
    }
}

/// A letter's first pages fanned out like a small stack of paper.
struct PageStack: View {
    let thumbnails: [UIImage]
    var width: CGFloat = 46

    var body: some View {
        let shown = Array(thumbnails.prefix(3))
        ZStack {
            ForEach(Array(shown.enumerated().reversed()), id: \.offset) { index, image in
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: width * 1.3)
                    .clipped()
                    .overlay(Rectangle().strokeBorder(Palette.rule, lineWidth: 1))
                    .shadow(color: Palette.ink.opacity(0.1), radius: 1.5, y: 1)
                    .rotationEffect(.degrees(index == 0 ? 0 : (index == 1 ? 4 : -5)))
            }
            if shown.isEmpty {
                Rectangle().fill(Palette.card)
                    .frame(width: width, height: width * 1.3)
                    .overlay(Rectangle().strokeBorder(Palette.rule, lineWidth: 1))
            }
        }
        .frame(width: width + 8, height: width * 1.3 + 8)
        .accessibilityHidden(true)
    }
}

extension CorrespondenceStatus {
    /// The line under a pen pal's name on the Pen pals screen.
    func summary(firstName: String) -> String {
        switch self {
        case .yourTurn(let days):
            "\(firstName)’s letter came \(Self.ago(days))"
        case .onItsWay(let day):
            "Your letter is on day \(day) in the post"
        case .quiet:
            "Waiting to hear back"
        case .new:
            "No letters yet"
        }
    }

    var badge: (text: String, color: Color)? {
        switch self {
        case .yourTurn: ("Reply", Palette.airmailRed)
        case .onItsWay(let day): ("Day \(day)", Palette.airmailBlue)
        case .quiet, .new: nil
        }
    }

    static func ago(_ days: Int) -> String {
        switch days {
        case 0: "today"
        case 1: "yesterday"
        default: "\(days) days ago"
        }
    }
}

extension LetterPage {
    var thumbnail: UIImage? { thumbnailData.flatMap(UIImage.init(data:)) }
}

extension Letter {
    /// The first three pages' thumbnails, all a page stack shows, so a long letter
    /// doesn't decode every page each time the timeline draws.
    var pageThumbnails: [UIImage] { sortedPages.prefix(3).compactMap(\.thumbnail) }
    var pageCount: Int { pages?.count ?? 0 }
}

extension PenPal {
    /// "Aino" from "Aino Virtanen", for friendlier lines like "Aino’s letter came today".
    var firstName: String {
        name.split(separator: " ").first.map(String.init) ?? name
    }
}
