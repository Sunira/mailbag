import Foundation

/// Turns what's typed in a card's Country field into an ISO 3166-1 alpha-2 code,
/// so cards from "Deutschland", "Germany" and "DE" all count as one country.
enum CountryCode {
    /// The code for a country name (in the phone's language or English), a common
    /// alternative name, or a code typed as-is. Nil for blanks and typos.
    static func code(for name: String) -> String? {
        code(for: name, includingPostalLanguages: false)
    }

    /// - Parameter includingPostalLanguages: also match names in the languages addresses
    ///   are often written in ("Deutschland", "España", "Россия"), for reading the back.
    static func code(for name: String, includingPostalLanguages: Bool) -> String? {
        let key = folded(name)
        guard !key.isEmpty else { return nil }
        if key.count == 2, CardID.isCountryCode(key) { return key.uppercased() }
        return table[key] ?? (includingPostalLanguages ? postalTable[key] : nil)
    }

    /// The name to show for a code, in the phone's language.
    static func name(for code: String) -> String {
        CardID.countryName(for: code) ?? code
    }

    private static func folded(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "&", with: "and")
    }

    /// Names people write that the system's region names don't cover.
    private static let aliases: [String: String] = [
        "usa": "US", "america": "US", "united states of america": "US",
        "uk": "GB", "great britain": "GB", "britain": "GB", "england": "GB",
        "scotland": "GB", "wales": "GB", "northern ireland": "GB",
        "russian federation": "RU", "czech republic": "CZ", "holland": "NL",
        "korea": "KR", "south korea": "KR", "republic of korea": "KR", "north korea": "KP",
        "turkey": "TR", "turkiye": "TR", "ivory coast": "CI", "burma": "MM",
        "hong kong": "HK", "macau": "MO", "macao": "MO", "vatican": "VA",
        "taiwan, roc": "TW", "republic of china": "TW", "prc": "CN",
        "the netherlands": "NL", "uae": "AE", "swaziland": "SZ", "macedonia": "MK",
    ]

    private static let table: [String: String] = names(in: [Locale.current, Locale(identifier: "en_US")], aliases: aliases)

    /// Names in languages addresses are commonly written in, kept apart so a typed
    /// Country field only ever matches the phone's language and English.
    private static let postalTable: [String: String] = names(
        in: ["de", "fr", "es", "it", "nl", "pt", "ru", "uk", "pl", "cs", "fi", "sv", "da", "nb", "zh", "ja", "ko", "tr", "el", "hu", "lt", "lv", "et", "be", "ro", "hr", "sk", "sl", "bg", "id", "th", "vi"]
            .map(Locale.init(identifier:)),
        aliases: [
            "brd": "DE", "rossiya": "RU", "rossija": "RU", "nippon": "JP", "nihon": "JP",
            "suomi": "FI", "eesti": "EE", "lietuva": "LT", "latvija": "LV", "polska": "PL",
            "cesko": "CZ", "magyarorszag": "HU", "hellas": "GR", "schweiz": "CH", "suisse": "CH",
            "svizzera": "CH", "helvetia": "CH", "belgie": "BE", "belgique": "BE", "nederland": "NL",
            "oesterreich": "AT", "osterreich": "AT", "deutschland": "DE", "espana": "ES", "italia": "IT",
            "sverige": "SE", "danmark": "DK", "norge": "NO", "island": "IS", "zhongguo": "CN",
            "u.s.a": "US", "u.s.a.": "US", "u.k": "GB", "u.k.": "GB", "united kingdom of great britain and northern ireland": "GB",
        ]
    )

    private static func names(in locales: [Locale], aliases: [String: String]) -> [String: String] {
        var table: [String: String] = [:]
        for region in Locale.Region.isoRegions {
            let code = region.identifier
            guard code.count == 2, code.allSatisfy(\.isLetter) else { continue }
            for locale in locales {
                if let name = locale.localizedString(forRegionCode: code), table[folded(name)] == nil {
                    table[folded(name)] = code
                }
            }
        }
        for (alias, code) in aliases { table[folded(alias)] = code }
        return table
    }
}

/// One country on the map screen: how many cards, and when the first one came (or went).
struct CountryTally: Equatable, Identifiable {
    let code: String
    var count: Int
    var firstDate: Date

    var id: String { code }
    var name: String { CountryCode.name(for: code) }
}

/// What a card's country and date mean for counting, independent of SwiftData.
struct CountedCard: Equatable {
    let country: String
    let direction: PostcardDirection
    let date: Date
}

enum CountryStats {
    /// Countries cards came from (received) or went to (sent), most cards first.
    /// Cards whose country isn't recognized are left out.
    static func tally(_ cards: [CountedCard], direction: PostcardDirection) -> [CountryTally] {
        var byCode: [String: CountryTally] = [:]
        for card in cards where card.direction == direction {
            guard let code = CountryCode.code(for: card.country) else { continue }
            if var entry = byCode[code] {
                entry.count += 1
                entry.firstDate = min(entry.firstDate, card.date)
                byCode[code] = entry
            } else {
                byCode[code] = CountryTally(code: code, count: 1, firstDate: card.date)
            }
        }
        return byCode.values.sorted {
            $0.count != $1.count ? $0.count > $1.count : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    /// The country a new card adds to the collection, or nil when it's blank,
    /// unrecognized, or already there for that direction.
    static func newCountry(_ card: CountedCard, among cards: [CountedCard]) -> String? {
        guard let code = CountryCode.code(for: card.country) else { return nil }
        let known = cards.contains { $0.direction == card.direction && CountryCode.code(for: $0.country) == code }
        return known ? nil : code
    }
}

extension Postcard {
    var counted: CountedCard { CountedCard(country: country, direction: direction, date: date) }
}
