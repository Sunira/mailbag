import Foundation
import Testing
@testable import Mailbag

struct YearInPostTests {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private var now: Date { date(2026, 11, 18) }

    private func make(_ period: RecapPeriod, cards: [RecapCard], exchanges: [RecapExchange] = [], home: String? = "DE", includeSentStamps: Bool = false) -> YearInPost {
        YearInPost.make(period: period, cards: cards, exchanges: exchanges, home: home, includeSentStamps: includeSentStamps, now: now, calendar: Self.calendar)
    }

    // MARK: Periods

    @Test("Periods: this year so far first, then earlier years with post, newest first")
    func availablePeriods() {
        let dates = [date(2024, 3, 1), date(2026, 2, 1), date(2024, 8, 1), date(2022, 1, 5)]
        #expect(RecapPeriod.available(dates: dates, now: now, calendar: Self.calendar) == [.yearToDate(2026), .year(2024), .year(2022)])
        #expect(RecapPeriod.available(dates: [], now: now, calendar: Self.calendar) == [.yearToDate(2026)])
    }

    @Test("A whole year runs 1 January to 1 January; so far stops at the end of today")
    func intervals() {
        let year = RecapPeriod.year(2025).interval(now: now, calendar: Self.calendar)
        #expect(year.start == Self.calendar.date(from: DateComponents(year: 2025, month: 1, day: 1)))
        #expect(year.end == Self.calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))

        let soFar = RecapPeriod.yearToDate(2026)
        #expect(soFar.contains(date(2026, 11, 18), now: now, calendar: Self.calendar))
        #expect(!soFar.contains(date(2026, 11, 19), now: now, calendar: Self.calendar))
        #expect(!soFar.contains(date(2025, 12, 31), now: now, calendar: Self.calendar))
        #expect(RecapPeriod.year(2025).contains(date(2025, 12, 31), now: now, calendar: Self.calendar))
        #expect(!RecapPeriod.year(2025).contains(date(2026, 1, 1), now: now, calendar: Self.calendar))
    }

    @Test("Period titles")
    func titles() {
        #expect(RecapPeriod.year(2025).title == "2025")
        #expect(RecapPeriod.yearToDate(2026).title == "2026 so far")
    }

    // MARK: Counting

    @Test("Counts only the period's cards, in and out, and their countries")
    func counts() {
        let cards = [
            RecapCard(key: 0, country: "Finland", direction: .received, date: date(2025, 2, 1)),
            RecapCard(key: 1, country: "Japan", direction: .received, date: date(2025, 3, 1)),
            RecapCard(key: 2, country: "Finland", direction: .received, date: date(2025, 4, 1)),
            RecapCard(key: 3, country: "Brazil", direction: .sent, date: date(2025, 5, 1)),
            RecapCard(key: 4, country: "Japan", direction: .sent, date: date(2026, 5, 1)),
            RecapCard(key: 5, country: "Atlantis", direction: .received, date: date(2025, 6, 1)),
        ]
        let recap = make(.year(2025), cards: cards)
        #expect(recap.received == 4)
        #expect(recap.sent == 1)
        #expect(recap.countries == ["FI", "BR", "JP"])
        #expect(recap.receivedFrom == 2)
        #expect(recap.sentTo == 1)
    }

    @Test("New countries are ones never seen before the period, either way")
    func newCountries() {
        let cards = [
            RecapCard(key: 0, country: "Finland", direction: .sent, date: date(2024, 6, 1)),
            RecapCard(key: 1, country: "Finland", direction: .received, date: date(2025, 2, 1)),
            RecapCard(key: 2, country: "Japan", direction: .received, date: date(2025, 3, 1)),
        ]
        #expect(make(.year(2025), cards: cards).newCountries == ["JP"])
    }

    // MARK: Farthest

    @Test("The farthest card is measured from home, and home itself never counts")
    func farthest() throws {
        let cards = [
            RecapCard(key: 0, country: "Netherlands", direction: .received, date: date(2026, 2, 1)),
            RecapCard(key: 1, country: "New Zealand", direction: .sent, date: date(2026, 3, 1)),
            RecapCard(key: 2, country: "Japan", direction: .received, date: date(2026, 4, 1)),
            RecapCard(key: 3, country: "Germany", direction: .received, date: date(2026, 5, 1)),
        ]
        let farthest = try #require(make(.yearToDate(2026), cards: cards).farthest)
        #expect(farthest.cardKey == 1)
        #expect(farthest.code == "NZ")
        #expect(farthest.direction == .sent)
        #expect((17_000...19_500).contains(farthest.kilometres))

        let onlyHome = [RecapCard(key: 0, country: "Germany", direction: .received, date: date(2026, 5, 1))]
        #expect(make(.yearToDate(2026), cards: onlyHome).farthest == nil)
        #expect(make(.yearToDate(2026), cards: cards, home: nil).farthest == nil)
    }

    @Test("Home is where most sent cards' IDs come from, else the phone's region")
    func home() {
        #expect(YearInPost.home(sentIDs: ["NL-123456", "DE-12345", "DE-99999", ""], fallback: "US") == "DE")
        #expect(YearInPost.home(sentIDs: ["", "not an id"], fallback: "us") == "US")
        #expect(YearInPost.home(sentIDs: [], fallback: nil) == nil)
    }

    @Test("Country centres give sensible distances")
    func distances() throws {
        let helsinkiToTokyo = try #require(CountryCentres.kilometres(from: "FI", to: "JP"))
        #expect((7_000...8_500).contains(helsinkiToTokyo))
        #expect(CountryCentres.kilometres(from: "DE", to: "DE") == 0)
        #expect(CountryCentres.kilometres(from: "DE", to: "XX") == nil)
        #expect(CountryCentres.contains("sg"))
    }

    @Test("Distances round to the nearest hundred, in miles where they're used")
    func formattedDistance() {
        let farthest = YearInPost.Farthest(cardKey: 0, code: "NZ", direction: .received, kilometres: 18_234)
        #expect(farthest.formattedDistance(locale: Locale(identifier: "en_GB")) == "18,200 km")
        #expect(farthest.formattedDistance(locale: Locale(identifier: "en_US")) == "11,300 miles")
    }

    // MARK: Stamps and pen pals

    @Test("Stamps: received cards only unless sent ones are included, one card per country")
    func stamps() {
        let cards = [
            RecapCard(key: 0, country: "Japan", direction: .received, date: date(2026, 1, 2), stampCount: 1),
            RecapCard(key: 1, country: "Finland", direction: .received, date: date(2026, 1, 3), stampCount: 2),
            RecapCard(key: 2, country: "Finland", direction: .received, date: date(2026, 1, 4), stampCount: 1),
            RecapCard(key: 3, country: "Brazil", direction: .sent, date: date(2026, 1, 5), stampCount: 4),
            RecapCard(key: 4, country: "Peru", direction: .received, date: date(2026, 1, 6)),
        ]
        let recap = make(.yearToDate(2026), cards: cards)
        #expect(recap.stamps == 4)
        #expect(recap.stampCountries == 2)
        #expect(recap.stampCards == [1, 0])

        let withSent = make(.yearToDate(2026), cards: cards, includeSentStamps: true)
        #expect(withSent.stamps == 8)
        #expect(withSent.stampCards == [3, 1, 0])
    }

    @Test("At most four stamps are shown")
    func stampLimit() {
        let countries = ["Japan", "Finland", "Brazil", "Peru", "Chile", "Kenya"]
        let cards = countries.enumerated().map { index, country in
            RecapCard(key: index, country: country, direction: .received, date: date(2026, 2, index + 1), stampCount: 1)
        }
        #expect(make(.yearToDate(2026), cards: cards).stampCards.count == YearInPost.stampLimit)
    }

    @Test("Pen pals: letters each way, postcards swapped, and how many people")
    func penPals() {
        let exchanges = [
            RecapExchange(kind: .letter, direction: .sent, date: date(2025, 1, 10), penPal: 0),
            RecapExchange(kind: .letter, direction: .received, date: date(2025, 2, 10), penPal: 0),
            RecapExchange(kind: .letter, direction: .sent, date: date(2025, 3, 10), penPal: 1),
            RecapExchange(kind: .postcard, direction: .received, date: date(2025, 4, 10), penPal: 2),
            RecapExchange(kind: .letter, direction: .sent, date: date(2024, 3, 10), penPal: 3),
        ]
        let recap = make(.year(2025), cards: [], exchanges: exchanges)
        #expect(recap.penPals.lettersWritten == 2)
        #expect(recap.penPals.lettersReceived == 1)
        #expect(recap.penPals.postcards == 1)
        #expect(recap.penPals.people == 3)
        #expect(!recap.isEmpty)
        #expect(make(.year(2023), cards: [], exchanges: exchanges).isEmpty)
    }
}
