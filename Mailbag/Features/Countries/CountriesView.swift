import SwiftUI
import SwiftData

/// The world map: every country cards have come from, or gone to.
struct CountriesView: View {
    /// Cards swapped with a pen pal stay off the map; they live on the pen pal's screen.
    @Query(filter: #Predicate<Postcard> { $0.penPal == nil }, sort: \Postcard.date) private var postcards: [Postcard]
    @State private var direction: PostcardDirection = .received
    @State private var showingYearInPost = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var cards: [CountedCard] { postcards.map(\.counted) }

    var body: some View {
        let cards = self.cards
        let received = CountryStats.tally(cards, direction: .received)
        let sent = CountryStats.tally(cards, direction: .sent)
        let shown = direction == .received ? received : sent

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                title(count: shown.count)
                Text(summary(received: received, sent: sent))
                    .mailbagFont(.body)
                    .foregroundStyle(Palette.inkMuted)
                    .padding(.top, 8)

                Button {
                    showingYearInPost = true
                } label: {
                    Label("Your year in post", systemImage: "calendar")
                }
                .buttonStyle(OutlineButtonStyle())
                .padding(.top, 16)

                PillPicker(options: PostcardDirection.allCases, selection: $direction.animation(.snappy)) {
                    $0 == .received ? "Received from" : "Sent to"
                }
                .padding(.top, 16)

                mapCard(shown)
                    .padding(.top, 16)

                if shown.isEmpty {
                    Text(direction == .received
                         ? "Countries fill in as you tuck received cards into the mailbag."
                         : "Countries fill in as you add cards you’ve sent.")
                        .mailbagFont(.body)
                        .foregroundStyle(Palette.inkMuted)
                        .padding(.top, 22)
                } else {
                    MonoLabel(direction == .received ? "Most cards from" : "Most cards to")
                        .padding(.top, 22)
                    LazyVStack(spacing: 0) {
                        ForEach(shown) { row($0) }
                    }
                    .padding(.top, 4)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Palette.paper.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) { MonoLabel("Countries") }
        }
        .sheet(isPresented: $showingYearInPost) {
            YearInPostView()
        }
    }

    private func title(count: Int) -> some View {
        let accent = Text("so far")
            .font(MailbagTextStyle.titleItalic.font(for: dynamicTypeSize))
            .foregroundStyle(Palette.airmailRed)
        let noun = count == 1 ? "country" : "countries"
        return Group {
            if count == 0 {
                Text("No countries yet")
            } else {
                Text("\(count) \(noun) \(accent)")
            }
        }
        .mailbagFont(.title)
        .foregroundStyle(Palette.ink)
        .accessibilityAddTraits(.isHeader)
    }

    private func summary(received: [CountryTally], sent: [CountryTally]) -> String {
        func cards(_ tallies: [CountryTally]) -> Int { tallies.reduce(0) { $0 + $1.count } }
        func countries(_ n: Int) -> String { n == 1 ? "1 country" : "\(n) countries" }
        let receivedCards = cards(received), sentCards = cards(sent)
        let receivedPart = "\(receivedCards == 1 ? "1 card" : "\(receivedCards) cards") received from \(countries(received.count))"
        return "\(receivedPart), \(sentCards) sent to \(sent.count)."
    }

    private func mapCard(_ shown: [CountryTally]) -> some View {
        let fill = direction == .received ? Palette.airmailBlue : Palette.airmailRed
        return VStack(alignment: .leading, spacing: 10) {
            WorldMapView(filled: Set(shown.map(\.code)), fill: fill)
                .accessibilityElement()
                .accessibilityLabel("World map")
                .accessibilityValue(shown.isEmpty ? "No countries filled in yet" : shown.map(\.name).formatted(.list(type: .and)))
            HStack(spacing: 16) {
                legend(fill, direction == .received ? "Received from" : "Sent to")
                legend(Palette.hairline, "Not yet")
            }
            .accessibilityHidden(true)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.hairline, lineWidth: 1))
    }

    private func legend(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
            MonoLabel(label)
        }
    }

    private func row(_ tally: CountryTally) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(tally.name)
                .mailbagFont(.cardTitle)
                .foregroundStyle(Palette.ink)
            Spacer(minLength: 8)
            MonoLabel(tally.count == 1 ? "1 card" : "\(tally.count) cards")
        }
        .padding(.vertical, 12)
        .frame(minHeight: 44)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }
}
