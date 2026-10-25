import Foundation
import Testing
@testable import Mailbag

struct CountryStatsTests {
    private func card(_ country: String, _ direction: PostcardDirection = .received, day: Int = 1) -> CountedCard {
        CountedCard(country: country, direction: direction, date: Date(timeIntervalSince1970: Double(day) * 86_400))
    }

    @Test("Names, codes and common alternatives all find the country", arguments: [
        ("Germany", "DE"), ("  germany ", "DE"), ("DE", "DE"), ("de", "DE"),
        ("USA", "US"), ("United States", "US"), ("UK", "GB"), ("Cote d’Ivoire", "CI"),
        ("Czech Republic", "CZ"), ("Czechia", "CZ"), ("Taiwan", "TW"), ("Russia", "RU"),
    ])
    func codes(name: String, code: String) {
        #expect(CountryCode.code(for: name) == code)
    }

    @Test("Blanks and typos aren't countries", arguments: ["", "   ", "Germny", "Narnia", "XX"])
    func unknown(name: String) {
        #expect(CountryCode.code(for: name) == nil)
    }

    @Test("Tally counts each country once per spelling, most cards first")
    func tally() {
        let cards = [
            card("Finland", day: 5), card("Germany", day: 3), card("DE", day: 1), card("Deutschland?", day: 2),
            card("Finland", day: 4), card("Germany", day: 9), card("Brazil", .sent),
        ]
        let received = CountryStats.tally(cards, direction: .received)
        #expect(received.map(\.code) == ["DE", "FI"])
        #expect(received.map(\.count) == [3, 2])
        #expect(received[0].firstDate == Date(timeIntervalSince1970: 86_400))
        #expect(CountryStats.tally(cards, direction: .sent).map(\.code) == ["BR"])
    }

    @Test("Equal counts sort by name")
    func tallyTies() {
        let tally = CountryStats.tally([card("Japan"), card("Austria"), card("Chile")], direction: .received)
        #expect(tally.map(\.code) == ["AT", "CL", "JP"])
    }

    @Test("A new country is one the collection doesn't have for that direction")
    func newCountry() {
        let cards = [card("United States"), card("Brazil", .sent)]
        #expect(CountryStats.newCountry(card("Finland"), among: cards) == "FI")
        #expect(CountryStats.newCountry(card("USA"), among: cards) == nil)
        #expect(CountryStats.newCountry(card("Brazil"), among: cards) == "BR")
        #expect(CountryStats.newCountry(card("Brazil", .sent), among: cards) == nil)
        #expect(CountryStats.newCountry(card("Finland"), among: []) == "FI")
        #expect(CountryStats.newCountry(card(""), among: cards) == nil)
        #expect(CountryStats.newCountry(card("Narnia"), among: cards) == nil)
    }
}

struct WorldMapTests {
    @Test("The bundled map has outlines for big countries and dots for tiny ones")
    func bundledMap() {
        let map = WorldMapData.shared
        #expect(map.shapes.count > 150)
        for code in ["DE", "FI", "US", "TW", "BR", "RU"] { #expect(map.shapes[code] != nil, "\(code)") }
        for code in ["SG", "MT", "HK"] { #expect(map.dots[code] != nil, "\(code)") }
        #expect(map.shapes["AQ"] == nil)
    }

    @Test("Zooming to France frames mainland France, not French Guiana too")
    func focusOnLargestPiece() throws {
        let map = WorldMapData.shared
        let france = try #require(map.focusRect(for: "FR"))
        #expect(france.width < map.width / 20)
    }

    @Test("The whole world is fitted and centred")
    func fitWorld() {
        let t = WorldMapData.transform(world: CGSize(width: 1000, height: 440), focus: nil, in: CGSize(width: 500, height: 500))
        #expect(t.a == 0.5)
        #expect(CGPoint(x: 500, y: 220).applying(t) == CGPoint(x: 250, y: 250))
    }

    @Test("A focused country lands in the middle")
    func fitFocus() {
        let focus = CGRect(x: 600, y: 100, width: 20, height: 30)
        let t = WorldMapData.transform(world: CGSize(width: 1000, height: 440), focus: focus, in: CGSize(width: 300, height: 300))
        let mid = CGPoint(x: focus.midX, y: focus.midY).applying(t)
        #expect(abs(mid.x - 150) < 0.001 && abs(mid.y - 150) < 0.001)
    }
}
