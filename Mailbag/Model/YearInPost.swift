import Foundation

/// The stretch of time a Year in post recap covers: a whole calendar year, or the
/// current year so far.
enum RecapPeriod: Hashable, Sendable, Identifiable {
    case year(Int)
    case yearToDate(Int)

    var id: String {
        switch self {
        case .year(let year): "\(year)"
        case .yearToDate(let year): "\(year)-so-far"
        }
    }

    var year: Int {
        switch self {
        case .year(let year), .yearToDate(let year): year
        }
    }

    var isSoFar: Bool {
        if case .yearToDate = self { return true }
        return false
    }

    /// "2026 so far" or "2025", for the period pills.
    var title: String {
        isSoFar ? "\(year) so far" : "\(year)"
    }

    /// Start of the year up to the start of the next one, or (so far) up to the end of today.
    func interval(now: Date = .now, calendar: Calendar = .current) -> DateInterval {
        let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? now
        let nextYear = calendar.date(byAdding: .year, value: 1, to: start) ?? now
        guard isSoFar else { return DateInterval(start: start, end: nextYear) }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        return DateInterval(start: start, end: max(start, min(nextYear, tomorrow)))
    }

    /// Whether a date falls in the period (the end is exclusive).
    func contains(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> Bool {
        let interval = interval(now: now, calendar: calendar)
        return date >= interval.start && date < interval.end
    }

    /// "1 Jan – 18 Nov 2026" so far, or just "2025" for a whole year, in the user's locale.
    func rangeLabel(now: Date = .now, calendar: Calendar = .current) -> String {
        guard isSoFar else { return "\(year)" }
        let interval = interval(now: now, calendar: calendar)
        let last = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? now
        var style = Date.IntervalFormatStyle(date: .abbreviated, time: .omitted)
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return (interval.start..<max(interval.start, last)).formatted(style)
    }

    /// This year so far, then every earlier year with post in it, newest first.
    static func available(dates: [Date], now: Date = .now, calendar: Calendar = .current) -> [RecapPeriod] {
        let current = calendar.component(.year, from: now)
        let earlier = Set(dates.map { calendar.component(.year, from: $0) }).filter { $0 < current }
        return [.yearToDate(current)] + earlier.sorted(by: >).map(RecapPeriod.year)
    }
}

/// A Mailbag card as the recap counts it. `key` points back at the card it came from.
struct RecapCard: Equatable, Sendable {
    var key: Int
    var country: String
    var direction: PostcardDirection
    var date: Date
    var postcrossingID: String = ""
    var stampCount: Int = 0
}

/// A letter or postcard swapped with a pen pal. `penPal` tells pen pals apart.
struct RecapExchange: Equatable, Sendable {
    enum Kind: Sendable { case letter, postcard }
    var kind: Kind
    var direction: PostcardDirection
    var date: Date
    var penPal: Int
}

/// Everything on one Year in post recap. Plain values, worked out by `YearInPost.make`.
struct YearInPost: Equatable, Sendable {
    struct Farthest: Equatable, Sendable {
        var cardKey: Int
        var code: String
        var direction: PostcardDirection
        var kilometres: Double
    }

    struct PenPals: Equatable, Sendable {
        var lettersWritten = 0
        var lettersReceived = 0
        var postcards = 0
        var people = 0

        var letters: Int { lettersWritten + lettersReceived }
        var isEmpty: Bool { letters + postcards == 0 }
    }

    var period: RecapPeriod
    var received = 0
    var sent = 0
    /// Every country cards came from or went to, most cards first.
    var countries: [String] = []
    var receivedFrom = 0
    var sentTo = 0
    /// Countries whose first card ever (either way) is in this period.
    var newCountries: [String] = []
    var farthest: Farthest?
    var stamps = 0
    var stampCountries = 0
    /// Cards to show a stamp from: one per country, countries with the most stamps first.
    var stampCards: [Int] = []
    var penPals = PenPals()

    var cards: Int { received + sent }
    var isEmpty: Bool { cards == 0 && penPals.isEmpty }
}

extension YearInPost {
    /// How many stamps the recap shows at most.
    static let stampLimit = 4

    /// Works out a recap.
    /// - Parameters:
    ///   - cards: every Mailbag card (not just the period's), so new countries can be told from old ones.
    ///   - exchanges: letters and postcards with pen pals, which count only under Pen pals.
    ///   - home: where you post from, for the farthest card.
    ///   - includeSentStamps: also count stamps on cards you sent, as the Stamps page can.
    static func make(
        period: RecapPeriod,
        cards: [RecapCard],
        exchanges: [RecapExchange],
        home: String?,
        includeSentStamps: Bool = false,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> YearInPost {
        var recap = YearInPost(period: period)
        let inPeriod = cards.filter { period.contains($0.date, now: now, calendar: calendar) }

        recap.received = inPeriod.count { $0.direction == .received }
        recap.sent = inPeriod.count { $0.direction == .sent }

        // Countries, most cards first.
        let coded = inPeriod.compactMap { card in CountryCode.code(for: card.country).map { (card, $0) } }
        var counts: [String: Int] = [:]
        for (_, code) in coded { counts[code, default: 0] += 1 }
        recap.countries = sortedByCount(counts)
        recap.receivedFrom = Set(coded.filter { $0.0.direction == .received }.map(\.1)).count
        recap.sentTo = Set(coded.filter { $0.0.direction == .sent }.map(\.1)).count

        let start = period.interval(now: now, calendar: calendar).start
        let seenBefore = Set(cards.filter { $0.date < start }.compactMap { CountryCode.code(for: $0.country) })
        recap.newCountries = recap.countries.filter { !seenBefore.contains($0) }

        // Farthest: where a received card came from, or a sent one went.
        if let home = home?.uppercased() {
            for (card, code) in coded where code != home {
                guard let distance = CountryCentres.kilometres(from: home, to: code) else { continue }
                if distance > (recap.farthest?.kilometres ?? 0) {
                    recap.farthest = Farthest(cardKey: card.key, code: code, direction: card.direction, kilometres: distance)
                }
            }
        }

        // Stamps: a total, and one card per country to show a stamp from.
        let stamped = inPeriod.filter { $0.stampCount > 0 && (includeSentStamps || $0.direction == .received) }
        recap.stamps = stamped.reduce(0) { $0 + $1.stampCount }
        var stampsByCountry: [String: Int] = [:]
        var firstCard: [String: Int] = [:]
        for card in stamped.sorted(by: { $0.date < $1.date }) {
            guard let code = CountryCode.code(for: card.country) else { continue }
            stampsByCountry[code, default: 0] += card.stampCount
            if firstCard[code] == nil { firstCard[code] = card.key }
        }
        recap.stampCountries = stampsByCountry.count
        recap.stampCards = sortedByCount(stampsByCountry).prefix(stampLimit).compactMap { firstCard[$0] }
        // Stamps from cards whose country isn't recognised still get shown if there's room.
        if recap.stampCards.count < stampLimit {
            let unplaced = stamped.filter { CountryCode.code(for: $0.country) == nil }.map(\.key)
            recap.stampCards += unplaced.prefix(stampLimit - recap.stampCards.count)
        }

        // Pen pals.
        let swapped = exchanges.filter { period.contains($0.date, now: now, calendar: calendar) }
        recap.penPals.lettersWritten = swapped.count { $0.kind == .letter && $0.direction == .sent }
        recap.penPals.lettersReceived = swapped.count { $0.kind == .letter && $0.direction == .received }
        recap.penPals.postcards = swapped.count { $0.kind == .postcard }
        recap.penPals.people = Set(swapped.map(\.penPal)).count

        return recap
    }

    /// Where you post from: the country most of your sent cards' IDs start with
    /// (a Postcrossing ID begins with the sender's country), else the phone's region.
    static func home(sentIDs: [String], fallback: String? = Locale.current.region?.identifier) -> String? {
        var counts: [String: Int] = [:]
        for id in sentIDs {
            if let code = CardID.senderCountryCode(in: id.trimmingCharacters(in: .whitespaces)) {
                counts[code, default: 0] += 1
            }
        }
        if let best = counts.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }) {
            return best.key
        }
        return fallback.flatMap { CardID.isCountryCode($0) ? $0.uppercased() : nil }
    }

    /// Codes, most first; ties go alphabetically by name so the order is stable.
    private static func sortedByCount(_ counts: [String: Int]) -> [String] {
        counts.sorted {
            $0.value != $1.value
                ? $0.value > $1.value
                : CountryCode.name(for: $0.key).localizedStandardCompare(CountryCode.name(for: $1.key)) == .orderedAscending
        }
        .map(\.key)
    }
}

extension YearInPost.Farthest {
    /// "17,400 km" (or miles where they're used), rounded to the nearest hundred.
    func formattedDistance(locale: Locale = .current) -> String {
        let miles = locale.measurementSystem == .us
        let value = miles ? kilometres / 1.609344 : kilometres
        let rounded = (value / 100).rounded() * 100
        let number = Int(rounded).formatted(.number.locale(locale))
        return "\(number) \(miles ? "miles" : "km")"
    }
}
