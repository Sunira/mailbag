import Foundation

/// One thing that went back or forth with a pen pal: a letter or a postcard.
/// Plain values, so the "whose turn is it" rules can be tested without SwiftData.
struct Exchange: Equatable, Sendable {
    var direction: PostcardDirection
    var sentDate: Date?
    var receivedDate: Date?
    /// The date it's filed under (arrival for incoming, posting for outgoing).
    var date: Date
    /// Whether it reached the other side. Can be true without a `receivedDate`
    /// (a sent postcard marked as arrived, where the day isn't known).
    var arrived: Bool

    init(direction: PostcardDirection, sentDate: Date?, receivedDate: Date?, date: Date, arrived: Bool? = nil) {
        self.direction = direction
        self.sentDate = sentDate
        self.receivedDate = receivedDate
        self.date = date
        self.arrived = arrived ?? (direction == .received || receivedDate != nil)
    }
}

/// Where a correspondence stands, which decides the section on the Pen pals screen.
enum CorrespondenceStatus: Equatable, Sendable {
    /// Their letter is the latest one. `days` since it arrived.
    case yourTurn(days: Int)
    /// Your letter is the latest, hasn't been marked as arrived, and was posted recently.
    /// `day` is the day in transit, counting the posting day as day 1.
    case onItsWay(day: Int)
    /// Nothing for a while, or your letter arrived and you're waiting to hear back.
    case quiet
    /// No letters or postcards yet.
    case new

    enum Section: Int, CaseIterable, Comparable, Sendable {
        case yourTurn, onItsWay, quiet

        var title: String {
            switch self {
            case .yourTurn: "Your turn"
            case .onItsWay: "On its way"
            case .quiet: "Quiet for a while"
            }
        }

        static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    var section: Section {
        switch self {
        case .yourTurn: .yourTurn
        case .onItsWay: .onItsWay
        case .quiet, .new: .quiet
        }
    }
}

enum Correspondence {
    /// A sent letter not marked as arrived counts as "on its way" for this many days,
    /// then the correspondence goes quiet (Postcrossing uses the same 60 days for cards).
    static let travellingLimit = 60

    /// Whole calendar days between two dates (0 on the same day), in the given calendar.
    static func days(from start: Date, to end: Date, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day ?? 0
    }

    /// The newest exchange; on the same date, an arrival beats a sending, since a
    /// letter that comes in the day you posted yours still needs an answer.
    static func latest(_ exchanges: [Exchange], calendar: Calendar = .current) -> Exchange? {
        exchanges.max { a, b in
            let dayA = calendar.startOfDay(for: a.date), dayB = calendar.startOfDay(for: b.date)
            if dayA != dayB { return dayA < dayB }
            if a.direction != b.direction { return a.direction == .sent }
            return a.date < b.date
        }
    }

    static func status(of exchanges: [Exchange], now: Date = .now, calendar: Calendar = .current) -> CorrespondenceStatus {
        guard let latest = latest(exchanges, calendar: calendar) else { return .new }
        let since = max(0, days(from: latest.date, to: now, calendar: calendar))
        switch latest.direction {
        case .received:
            return .yourTurn(days: since)
        case .sent:
            if !latest.arrived, since < travellingLimit {
                return .onItsWay(day: since + 1)
            }
            return .quiet
        }
    }

    /// Days in the post, when both ends are known and make sense.
    static func transitDays(_ exchange: Exchange, calendar: Calendar = .current) -> Int? {
        guard let sent = exchange.sentDate, let received = exchange.receivedDate else { return nil }
        let days = days(from: sent, to: received, calendar: calendar)
        return days >= 0 ? days : nil
    }

    /// Average days in the post across everything with both dates, rounded; nil when nothing has both.
    static func averageTransitDays(_ exchanges: [Exchange], calendar: Calendar = .current) -> Int? {
        let all = exchanges.compactMap { transitDays($0, calendar: calendar) }
        guard !all.isEmpty else { return nil }
        return Int((Double(all.reduce(0, +)) / Double(all.count)).rounded())
    }

    /// Days you took to answer: from their letter arriving to yours being sent,
    /// for each of your letters that directly follows one of theirs. Newest first, like the timeline.
    static func replyGaps(_ exchanges: [Exchange], calendar: Calendar = .current) -> [(after: Exchange, days: Int)] {
        let ordered = exchanges.sorted { $0.date < $1.date }
        var gaps: [(Exchange, Int)] = []
        for (previous, next) in zip(ordered, ordered.dropFirst())
        where previous.direction == .received && next.direction == .sent {
            gaps.append((next, max(0, days(from: previous.date, to: next.date, calendar: calendar))))
        }
        return gaps.reversed()
    }
}

extension Letter {
    var exchange: Exchange {
        Exchange(direction: direction, sentDate: sentDate, receivedDate: receivedDate, date: date)
    }
}

extension Postcard {
    /// A pen pal postcard as an exchange. A sent card marked as arrived counts as
    /// received by them, though the arrival date isn't known.
    var exchange: Exchange {
        switch direction {
        case .received: Exchange(direction: .received, sentDate: nil, receivedDate: date, date: date)
        case .sent: Exchange(direction: .sent, sentDate: date, receivedDate: nil, date: date, arrived: isRegistered)
        }
    }
}

extension PenPal {
    var exchanges: [Exchange] {
        (letters ?? []).map(\.exchange) + (postcards ?? []).map(\.exchange)
    }

    func status(now: Date = .now) -> CorrespondenceStatus {
        Correspondence.status(of: exchanges, now: now)
    }
}

/// How the Pen pals list is ordered.
enum PenPalSort: String, CaseIterable, Sendable {
    /// Newest letter (either way) first.
    case recent
    /// Longest since the last letter (either way) first.
    case longestWait
    case name

    var title: String {
        switch self {
        case .recent: "Most recent"
        case .longestWait: "Longest wait"
        case .name: "Name"
        }
    }

    /// Sorts by `lastDate`, or by name. Anyone with no letters yet goes last when sorting
    /// by date, since there's nothing to measure; names break ties.
    func sorted<T>(_ items: [T], name: (T) -> String, lastDate: (T) -> Date?) -> [T] {
        let keyed = items.map { (item: $0, name: name($0), date: lastDate($0)) }
        func byName(_ a: (item: T, name: String, date: Date?), _ b: (item: T, name: String, date: Date?)) -> Bool {
            a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        return keyed.sorted { a, b in
            switch self {
            case .name:
                return byName(a, b)
            case .recent, .longestWait:
                switch (a.date, b.date) {
                case let (x?, y?) where x != y: return self == .recent ? x > y : x < y
                case (nil, _?): return false
                case (_?, nil): return true
                default: return byName(a, b)
                }
            }
        }.map(\.item)
    }
}

extension PenPal {
    /// When the newest letter or postcard, either way, is dated.
    var lastExchangeDate: Date? {
        Correspondence.latest(exchanges)?.date
    }
}
