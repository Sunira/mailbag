import SwiftUI

/// What the "new country!" moment needs to know about the card just saved.
struct NewCountryMoment: Identifiable, Equatable {
    let code: String
    let direction: PostcardDirection
    /// How many countries the collection has for this direction, counting this one.
    let number: Int
    let postcrossingID: String
    let date: Date
    /// Countries already filled in for this direction, drawn pale around the new one.
    let others: Set<String>

    var id: String { code }
    var name: String { CountryCode.name(for: code) }
}

/// Shown after "Tuck it into the mailbag" when the card is from (or to) a country
/// the collection didn't have yet.
struct NewCountryView: View {
    let moment: NewCountryMoment
    var onDone: () -> Void
    var onShowMap: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var stamped = false

    var body: some View {
        VStack(spacing: 0) {
            AirmailStripe().frame(height: 8)
            ScrollView {
                VStack(spacing: 0) {
                    MonoLabel("Country no. \(moment.number)", color: Palette.airmailRed)
                        .padding(.top, 36)
                    title
                        .padding(.top, 10)
                    map
                        .padding(.top, 28)
                    Text(caption)
                        .mailbagFont(.body)
                        .foregroundStyle(Palette.inkMuted)
                        .multilineTextAlignment(.center)
                        .padding(.top, 56)
                        .padding(.horizontal, 16)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
            VStack(spacing: 12) {
                Button("Lovely", action: onDone)
                    .buttonStyle(PrimaryButtonStyle())
                Button("See the map", action: onShowMap)
                    .buttonStyle(OutlineButtonStyle())
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 8)
        }
        .background(Palette.paper.ignoresSafeArea())
        .sensoryFeedback(.success, trigger: stamped)
        .task {
            try? await Task.sleep(for: .milliseconds(350))
            withAnimation(.spring(response: 0.32, dampingFraction: 0.55)) { stamped = true }
        }
    }

    private var title: some View {
        let place = moment.direction == .received ? "from \(moment.name)" : "to \(moment.name)"
        let accent = Text(place)
            .font(MailbagTextStyle.titleItalic.font(for: dynamicTypeSize))
            .foregroundStyle(Palette.airmailRed)
        return Text("Your first card \(accent)")
            .mailbagFont(.title)
            .foregroundStyle(Palette.ink)
            .multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
    }

    private var map: some View {
        AirmailFrame {
            WorldMapView(
                filled: moment.others,
                fill: moment.direction == .received ? Palette.airmailBlue : Palette.airmailRed,
                focus: moment.code
            )
            .frame(height: 290)
            .frame(maxWidth: .infinity)
        }
        .rotationEffect(.degrees(-1.2))
        .overlay(alignment: .bottomLeading) {
            Postmark(ring: ringText, number: moment.number)
                .frame(width: 124, height: 124)
                .rotationEffect(.degrees(-14))
                .scaleEffect(stamped ? 1 : 1.8)
                .opacity(stamped ? 1 : 0)
                .offset(x: -18, y: 40)
        }
        .accessibilityElement()
        .accessibilityLabel("Map with \(moment.name) filled in, and a postmark saying new country, number \(moment.number)")
    }

    private var ringText: String {
        let year = moment.date.formatted(.dateTime.year())
        return "New country · \(moment.name) · \(year) ·".uppercased()
    }

    private var caption: String {
        let card = moment.postcrossingID.isEmpty ? "The card" : moment.postcrossingID
        let others = moment.number - 1
        let onMap = switch others {
        case 0: "\(moment.name) is the first country on your map."
        case 1: "\(moment.name) is now on your map, next to 1 other."
        default: "\(moment.name) is now on your map, next to \(others) others."
        }
        return "\(card) is in your mailbag. \(onMap)"
    }
}

/// A round red postmark: text around the rim, the country's number in the middle.
struct Postmark: View {
    let ring: String
    let number: Int
    var color: Color = Palette.airmailRed

    var body: some View {
        // Fixed sizes: it's a drawing, and the moment's text carries the same news.
        let ringFont = MailbagTextStyle.mono.font(for: .large, scale: 11 / 12)
        let smallFont = MailbagTextStyle.mono.font(for: .large, scale: 9 / 12)
        let numberFont = MailbagTextStyle.titleItalic.font(for: .large, scale: 30 / 34)

        Canvas { context, size in
            let side = min(size.width, size.height)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let outer = side / 2 - 1.5

            func circle(_ radius: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            }
            context.fill(circle(outer), with: .color(Palette.card.opacity(0.9)))
            context.stroke(circle(outer), with: .color(color), lineWidth: 3)
            context.stroke(circle(side * 0.27), with: .color(color), lineWidth: 1.5)

            // The rim text, centred on the top and shrunk to fit long country names.
            let textRadius = side * 0.36
            let tracking: CGFloat = 2.2
            let glyphs = ring.map { context.resolve(Text(String($0)).font(ringFont).foregroundStyle(color)) }
            let natural = glyphs.map { $0.measure(in: size).width + tracking }
            let total = natural.reduce(0, +)
            let fit = min(1, (2 * .pi * textRadius * 0.96) / max(total, 1))
            var angle = -CGFloat.pi / 2 - (total * fit / textRadius) / 2
            for (glyph, width) in zip(glyphs, natural) {
                let step = width * fit / textRadius
                let mid = angle + step / 2
                var layer = context
                layer.translateBy(x: center.x + cos(mid) * textRadius, y: center.y + sin(mid) * textRadius)
                layer.rotate(by: .radians(mid + .pi / 2))
                layer.scaleBy(x: fit, y: fit)
                layer.draw(glyph, at: .zero, anchor: .center)
                angle += step
            }

            context.draw(Text("NO.").font(smallFont).foregroundStyle(color),
                         at: CGPoint(x: center.x, y: center.y - side * 0.08), anchor: .center)
            context.draw(Text("\(number)").font(numberFont).foregroundStyle(color),
                         at: CGPoint(x: center.x, y: center.y + side * 0.12), anchor: .center)
        }
        .accessibilityHidden(true)
    }
}
