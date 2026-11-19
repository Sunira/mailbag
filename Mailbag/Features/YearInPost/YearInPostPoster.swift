import SwiftUI
import UIKit

/// The images a poster shows, loaded before it's drawn (`ImageRenderer` can't wait for them).
struct YearInPostImages {
    var farthest: UIImage?
    /// Stamp image and outline, in the recap's `stampCards` order.
    var stamps: [(image: UIImage, outline: StampOutline)] = []
}

/// The shareable Year in post image: a fixed-size poster on Paper, framed by airmail
/// stripes, drawn the same on screen and in the exported image.
struct YearInPostPoster: View {
    let recap: YearInPost
    let images: YearInPostImages
    let rangeLabel: String

    /// Points; rendered at 3× this makes a 1080-pixel-wide image.
    static let width: CGFloat = 360

    private static let tilts: [Double] = [-4, 3, -2, 5]

    var body: some View {
        VStack(spacing: 0) {
            AirmailStripe().frame(height: 10)
            VStack(alignment: .leading, spacing: 22) {
                header
                totals
                if !recap.countries.isEmpty { countries }
                if let farthest = recap.farthest { farthestCard(farthest) }
                if recap.stamps > 0 { stamps }
                if !recap.penPals.isEmpty { penPals }
                footer
            }
            .padding(.horizontal, 26)
            .padding(.top, 24)
            .padding(.bottom, 20)
            AirmailStripe().frame(height: 10)
        }
        .frame(width: Self.width)
        .background(Palette.paper)
        // The image is the same whatever text size the phone uses.
        .environment(\.dynamicTypeSize, .large)
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            MonoLabel("Year in post")
            let accent = Text(recap.period.isSoFar ? "so far" : "in post")
                .font(MailbagTextStyle.titleItalic.font(for: .large))
                .foregroundStyle(Palette.airmailRed)
            Text("Your \(String(recap.period.year)) \(accent)")
                .mailbagFont(.title)
                .foregroundStyle(Palette.ink)
        }
    }

    private var totals: some View {
        HStack(alignment: .top, spacing: 0) {
            total(recap.received, recap.received == 1 ? "Card in" : "Cards in")
            total(recap.sent, recap.sent == 1 ? "Card out" : "Cards out")
            total(recap.countries.count, recap.countries.count == 1 ? "Country" : "Countries")
        }
        .padding(.vertical, 14)
        .overlay(alignment: .top) { Rectangle().fill(Palette.rule).frame(height: 1) }
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.rule).frame(height: 1) }
    }

    private func total(_ value: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value.formatted())
                .mailbagFont(.title)
                .foregroundStyle(Palette.ink)
            MonoLabel(label)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var countries: some View {
        VStack(alignment: .leading, spacing: 10) {
            WorldMapView(filled: Set(recap.countries), fill: Palette.airmailBlue)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12).fill(Palette.card))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.hairline, lineWidth: 1))
            HStack(alignment: .firstTextBaseline) {
                Text(countriesLine)
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.inkMuted)
                Spacer(minLength: 8)
                if !recap.newCountries.isEmpty {
                    MonoLabel("\(recap.newCountries.count) new", color: Palette.airmailRed)
                }
            }
        }
    }

    private var countriesLine: String {
        func countries(_ n: Int) -> String { n == 1 ? "1 country" : "\(n) countries" }
        switch (recap.receivedFrom, recap.sentTo) {
        case (0, let to): return "Sent to \(countries(to))"
        case (let from, 0): return "Heard from \(countries(from))"
        case (let from, let to): return "Heard from \(countries(from)), sent to \(to)"
        }
    }

    private func farthestCard(_ farthest: YearInPost.Farthest) -> some View {
        HStack(alignment: .center, spacing: 16) {
            if let image = images.farthest {
                PostcardTileImage(image: image)
                    .frame(width: ImageProcessing.isPortrait(image) ? 64 : 104)
                    .rotationEffect(.degrees(-2.5))
                    .shadow(color: Palette.ink.opacity(0.18), radius: 6, y: 4)
            }
            VStack(alignment: .leading, spacing: 4) {
                MonoLabel("Farthest card")
                Text("\(farthest.direction == .received ? "From" : "To") \(CountryCode.name(for: farthest.code))")
                    .mailbagFont(.cardTitle)
                    .foregroundStyle(Palette.ink)
                Text("\(farthest.formattedDistance()) away")
                    .mailbagFont(.handwriting)
                    .foregroundStyle(Palette.inkMuted)
            }
            Spacer(minLength: 0)
        }
    }

    private var stamps: some View {
        VStack(alignment: .leading, spacing: 12) {
            MonoLabel(stampsLine)
            if !images.stamps.isEmpty {
                HStack(alignment: .center, spacing: 14) {
                    ForEach(Array(images.stamps.enumerated()), id: \.offset) { index, stamp in
                        PerforatedStamp(image: stamp.image, outline: stamp.outline, width: 62)
                            .rotationEffect(.degrees(Self.tilts[index % Self.tilts.count]))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 4)
            }
        }
    }

    private var stampsLine: String {
        let stamps = recap.stamps == 1 ? "1 stamp" : "\(recap.stamps) stamps"
        switch recap.stampCountries {
        case 0: return stamps
        case 1: return "\(stamps) from 1 country"
        case let n: return "\(stamps) from \(n) countries"
        }
    }

    private var penPals: some View {
        let pals = recap.penPals
        let people = pals.people == 1 ? "1 pen pal" : "\(pals.people) pen pals"
        let headline = pals.letters > 0
            ? "\(pals.letters == 1 ? "1 letter" : "\(pals.letters) letters") with \(people)"
            : "\(pals.postcards == 1 ? "1 postcard" : "\(pals.postcards) postcards") with \(people)"
        var details: [String] = []
        if pals.letters > 0 {
            details.append("\(pals.lettersWritten) written, \(pals.lettersReceived) received")
            if pals.postcards > 0 {
                details.append(pals.postcards == 1 ? "1 postcard swapped" : "\(pals.postcards) postcards swapped")
            }
        }
        return VStack(alignment: .leading, spacing: 4) {
            MonoLabel("Pen pals")
            Text(headline)
                .mailbagFont(.cardTitle)
                .foregroundStyle(Palette.ink)
            if !details.isEmpty {
                Text(details.joined(separator: " · "))
                    .mailbagFont(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }
        }
    }

    private var footer: some View {
        HStack {
            MonoLabel("Mailbag")
            Spacer()
            MonoLabel(rangeLabel)
        }
        .padding(.top, 4)
    }
}

extension YearInPostPoster {
    /// A sentence for VoiceOver, since the poster is shown as one image.
    var accessibilitySummary: String {
        var parts = ["Your \(recap.period.title) in post: \(recap.received) cards received, \(recap.sent) sent, \(recap.countries.count) countries"]
        if !recap.newCountries.isEmpty { parts.append("\(recap.newCountries.count) of them new") }
        if let farthest = recap.farthest {
            parts.append("farthest card \(farthest.direction == .received ? "from" : "to") \(CountryCode.name(for: farthest.code)), \(farthest.formattedDistance()) away")
        }
        if recap.stamps > 0 { parts.append("\(recap.stamps) stamps") }
        if !recap.penPals.isEmpty {
            parts.append("\(recap.penPals.letters) letters and \(recap.penPals.postcards) postcards with \(recap.penPals.people) pen pals")
        }
        return parts.joined(separator: ", ") + "."
    }

    /// The poster as a 3× image for sharing.
    @MainActor
    func rendered() -> UIImage? {
        let renderer = ImageRenderer(content: self)
        renderer.scale = 3
        renderer.isOpaque = true
        return renderer.uiImage
    }
}
