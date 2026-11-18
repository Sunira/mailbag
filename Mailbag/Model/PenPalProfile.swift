import Foundation

/// How a pen pal describes themself, which picks the set of drawn portraits.
enum PenPalGender: String, CaseIterable, Sendable {
    case notSet = ""
    case woman, man, nonBinary

    var title: String {
        switch self {
        case .notSet: "Not set"
        case .woman: "Woman"
        case .man: "Man"
        case .nonBinary: "Non-binary"
        }
    }
}

/// The drawn portraits in `Assets.xcassets/Avatars` (made by `scripts/make-avatars.py`).
enum Avatar {
    static let count = 5

    static func group(for gender: PenPalGender) -> String {
        switch gender {
        case .woman: "woman"
        case .man: "man"
        case .nonBinary, .notSet: "neutral"
        }
    }

    /// Asset name, e.g. "Avatars/woman-3". A choice outside 0..<5 falls back to a
    /// pick that stays the same for each pen pal (from when they were added).
    static func assetName(gender: PenPalGender, choice: Int, seed: Date) -> String {
        "Avatars/\(group(for: gender))-\(index(choice: choice, seed: seed) + 1)"
    }

    static func index(choice: Int, seed: Date) -> Int {
        if (0..<count).contains(choice) { return choice }
        let n = Int(seed.timeIntervalSinceReferenceDate.rounded(.down))
        return ((n % count) + count) % count
    }
}

/// A small symbol for an interest, when one fits. Pure, so it's tested.
enum InterestIcon {
    /// Keywords to SF Symbols, most specific first.
    static let table: [(keywords: [String], symbol: String)] = [
        (["stamp", "philatel"], "envelope.badge"),
        (["postcard", "letter", "postcross", "pen pal", "penpal", "writing to"], "envelope"),
        (["cat", "kitten"], "cat"),
        (["dog", "puppy"], "dog"),
        (["bird"], "bird"),
        (["fish", "aquarium"], "fish"),
        (["horse", "riding"], "figure.equestrian.sports"),
        (["book", "read", "reading", "novel", "librar", "poetry"], "book"),
        (["music", "song", "concert", "singing", "choir", "band"], "music.note"),
        (["piano", "keyboard"], "pianokeys"),
        (["guitar", "violin", "instrument"], "guitars"),
        (["travel", "trip", "abroad", "flight", "flying"], "airplane"),
        (["hik", "mountain", "trek", "climb"], "mountain.2"),
        (["camp", "camping", "outdoor", "forest", "nature"], "tree"),
        (["garden", "plant", "flower"], "leaf"),
        (["beach", "sea", "ocean", "swim", "surf", "surfing"], "water.waves"),
        (["photo", "camera"], "camera"),
        (["paint", "painting", "draw", "drawing", "art", "artist", "sketch", "illustrat"], "paintbrush"),
        (["knit", "crochet", "sew", "sewing", "embroider", "craft"], "scissors"),
        (["cook", "bak", "recipe", "food"], "fork.knife"),
        (["coffee", "tea", "café", "cafe"], "cup.and.saucer"),
        (["film", "movie", "cinema"], "film"),
        (["theater", "theatre", "drama"], "theatermasks"),
        (["game", "gaming", "chess", "puzzle", "board"], "gamecontroller"),
        (["football", "soccer"], "soccerball"),
        (["basketball"], "basketball"),
        (["tennis"], "tennis.racket"),
        (["cycl", "bike", "bicycle"], "bicycle"),
        (["run", "running", "marathon", "jog"], "figure.run"),
        (["yoga", "meditat"], "figure.yoga"),
        (["danc", "ballet"], "figure.dance"),
        (["ski", "skiing", "snowboard", "snow"], "snowflake"),
        (["star", "stargaz", "astronom", "space", "planet"], "moon.stars"),
        (["languag", "learning japanese", "learning french", "learning spanish", "learning german"], "character.bubble"),
        (["histor", "museum", "castle"], "building.columns"),
        (["science", "physics", "chemistr", "biolog"], "atom"),
        (["comput", "coding", "programm", "tech"], "laptopcomputer"),
        (["write", "writing", "journal", "diary", "calligraph"], "pencil"),
        (["anime", "manga", "comic"], "book.pages"),
        (["fashion", "cloth"], "tshirt"),
        (["sport", "gym", "fitness"], "figure.strengthtraining.traditional"),
        (["collect"], "square.grid.2x2"),
    ]

    /// Matched as whole words (or plurals), since as prefixes they'd catch "teacher", "season", "starting".
    static let wholeWords: Set<String> = ["cat", "dog", "tea", "sea", "art", "star", "band", "board", "snow", "game", "run", "read", "tech", "food", "ski", "camp", "draw", "paint", "space", "sew", "surf", "trip"]

    static func symbol(for interest: String) -> String? {
        let text = interest.lowercased()
        let words = text.split(whereSeparator: { !$0.isLetter }).map(String.init)
        for row in table {
            for keyword in row.keywords {
                let matches: Bool
                if keyword.contains(" ") {
                    matches = text.contains(keyword)
                } else if wholeWords.contains(keyword) {
                    matches = words.contains { $0 == keyword || $0 == keyword + "s" || $0 == keyword + "es" }
                } else {
                    matches = words.contains { $0.hasPrefix(keyword) }
                }
                if matches { return row.symbol }
            }
        }
        return nil
    }

    /// Up to `limit` different symbols for a list of interests, in order, each with the interest it came from.
    static func symbols(for interests: [String], limit: Int = 6) -> [(symbol: String, interest: String)] {
        var seen = Set<String>()
        var result: [(String, String)] = []
        for interest in interests {
            guard let symbol = symbol(for: interest), seen.insert(symbol).inserted else { continue }
            result.append((symbol, interest))
            if result.count == limit { break }
        }
        return result
    }
}
