import SwiftUI
import SwiftData

/// Year in post: a recap of one calendar year (or this year so far) as a poster
/// to share: cards in and out, countries, the farthest card, stamps and pen pals.
struct YearInPostView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Postcard.date) private var postcards: [Postcard]
    @Query private var letters: [Letter]
    @Query private var penPalList: [PenPal]
    @AppStorage(AppSettings.showSentStamps) private var showSentStamps = false

    @State private var period: RecapPeriod = .yearToDate(Calendar.current.component(.year, from: .now))
    /// The last poster drawn, with what it was drawn for. Only shown or shared while it
    /// still matches the selection, so a year's old poster never goes out under another.
    @State private var rendered: (key: RenderKey, image: UIImage)?
    @State private var sharing: SharedImages?

    /// Mailbag cards (not pen pal ones), as `YearInPost` counts them; `key` indexes `mailbagCards`.
    private var mailbagCards: [Postcard] { postcards.filter { $0.penPal == nil } }

    private var periods: [RecapPeriod] {
        RecapPeriod.available(dates: postcards.map(\.date) + letters.map(\.date))
    }

    private func recap(for cards: [Postcard]) -> YearInPost {
        let counted = cards.enumerated().map { index, card in
            RecapCard(
                key: index,
                country: card.country,
                direction: card.direction,
                date: card.date,
                postcrossingID: card.postcrossingID,
                stampCount: card.stamps?.count ?? 0
            )
        }
        var penPalKeys: [PersistentIdentifier: Int] = [:]
        for (index, penPal) in penPalList.enumerated() { penPalKeys[penPal.persistentModelID] = index }
        func key(_ penPal: PenPal?) -> Int? { penPal.flatMap { penPalKeys[$0.persistentModelID] } }

        let exchanges =
            letters.compactMap { letter in
                key(letter.penPal).map { RecapExchange(kind: .letter, direction: letter.direction, date: letter.date, penPal: $0) }
            }
            + postcards.compactMap { card in
                key(card.penPal).map { RecapExchange(kind: .postcard, direction: card.direction, date: card.date, penPal: $0) }
            }

        // Your sent cards' IDs say where you post from, pen pal ones included.
        let home = YearInPost.home(sentIDs: postcards.filter { $0.direction == .sent }.map(\.postcrossingID))
        return YearInPost.make(period: period, cards: counted, exchanges: exchanges, home: home, includeSentStamps: showSentStamps)
    }

    var body: some View {
        let cards = mailbagCards
        let recap = recap(for: cards)
        let key = RenderKey(recap: recap, cardCount: cards.count)
        let poster = rendered?.key == key ? rendered?.image : nil

        VStack(spacing: 0) {
            topBar
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    PillPicker(options: periods, selection: $period.animation(.snappy)) { $0.title }
                        .padding(.horizontal, 24)
                }
                .padding(.top, 12)
                .onChange(of: period) { _, newPeriod in
                    withAnimation(.snappy) { proxy.scrollTo(newPeriod, anchor: .center) }
                }
            }

            ScrollView {
                if recap.isEmpty {
                    emptyState
                } else {
                    posterPreview(recap, poster: poster)
                        .padding(.horizontal, 24)
                        .padding(.top, 20)
                        .padding(.bottom, 24)
                }
            }
        }
        .background(Palette.paper.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !recap.isEmpty {
                Button {
                    if let poster { sharing = SharedImages(images: [poster]) }
                } label: {
                    Label("Share your year", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(poster == nil)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(Palette.paper)
            }
        }
        .task(id: key) {
            await render(recap, cards: cards, key: key)
        }
        .sheet(item: $sharing) { share in
            ActivitySheet(items: share.images)
                .presentationDetents([.medium, .large])
                .ignoresSafeArea()
        }
    }

    // MARK: Sections

    private var topBar: some View {
        HStack {
            Spacer()
            MonoLabel("Year in post")
            Spacer()
        }
        .overlay(alignment: .trailing) {
            CircleIconButton(systemName: "xmark", accessibilityLabel: "Close Year in post") { dismiss() }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
    }

    @ViewBuilder
    private func posterPreview(_ recap: YearInPost, poster: UIImage?) -> some View {
        if let poster {
            Image(uiImage: poster)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: YearInPostPoster.width + 40)
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .shadow(color: Palette.ink.opacity(0.18), radius: 12, y: 8)
                .rotationEffect(.degrees(-0.8))
                .frame(maxWidth: .infinity)
                .accessibilityElement()
                .accessibilityLabel(YearInPostPoster(recap: recap, images: YearInPostImages(), rangeLabel: "").accessibilitySummary)
                .accessibilityAddTraits(.isImage)
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 320)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Text(period.isSoFar ? "Nothing in the post yet this year" : "Nothing in the post in \(String(period.year))")
                .mailbagFont(.hint)
                .foregroundStyle(Palette.ink)
            Text("Your year fills in as you tuck cards into the mailbag and log letters with pen pals.")
                .mailbagFont(.body)
                .foregroundStyle(Palette.inkMuted)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 40)
        .padding(.top, 60)
    }

    // MARK: Rendering

    /// Redraws when the recap changes, or cards are added (a new thumbnail or stamp).
    private struct RenderKey: Equatable {
        var recap: YearInPost
        var cardCount: Int
    }

    /// Loads the farthest card's front and the chosen stamps off the main actor, then draws the poster.
    private func render(_ recap: YearInPost, cards: [Postcard], key: RenderKey) async {
        let farthestData = recap.farthest.flatMap { cards.indices.contains($0.cardKey) ? cards[$0.cardKey] : nil }
            .flatMap { $0.thumbnailData ?? $0.frontImageData }
        let stamps: [(Data, StampOutline)] = recap.stampCards.compactMap { key in
            guard cards.indices.contains(key), let stamp = cards[key].sortedStamps.first, let data = stamp.imageData else { return nil }
            return (data, stamp.outline)
        }

        let images = await Task.detached(priority: .userInitiated) { () -> YearInPostImages in
            YearInPostImages(
                farthest: farthestData.flatMap(UIImage.init(data:)),
                stamps: stamps.compactMap { data, outline in UIImage(data: data).map { ($0, outline) } }
            )
        }.value
        guard !Task.isCancelled else { return }

        let view = YearInPostPoster(recap: recap, images: images, rangeLabel: recap.period.rangeLabel())
        if let image = view.rendered() { rendered = (key, image) }
    }
}
