import Foundation
import Testing
@testable import Mailbag

struct CorrespondenceTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func day(_ n: Int) -> Date { Date(timeIntervalSince1970: Double(n) * 86_400 + 3_600) }

    private func received(_ arrived: Int, sent: Int? = nil) -> Exchange {
        Exchange(direction: .received, sentDate: sent.map(day), receivedDate: day(arrived), date: day(arrived))
    }

    private func sent(_ posted: Int, arrived: Int? = nil) -> Exchange {
        Exchange(direction: .sent, sentDate: day(posted), receivedDate: arrived.map(day), date: day(posted))
    }

    @Test("No letters yet is new, and files under Quiet")
    func empty() {
        let status = Correspondence.status(of: [], now: day(10), calendar: calendar)
        #expect(status == .new)
        #expect(status.section == .quiet)
    }

    @Test("Their letter last means it's your turn, counting days since it came")
    func yourTurn() {
        let status = Correspondence.status(of: [sent(1, arrived: 9), received(20)], now: day(32), calendar: calendar)
        #expect(status == .yourTurn(days: 12))
    }

    @Test("Your letter last and not arrived is on its way, posting day is day 1")
    func onItsWay() {
        #expect(Correspondence.status(of: [received(1), sent(5)], now: day(5), calendar: calendar) == .onItsWay(day: 1))
        #expect(Correspondence.status(of: [received(1), sent(5)], now: day(18), calendar: calendar) == .onItsWay(day: 14))
    }

    @Test("Your first letter to a new pen pal is on its way, under On its way")
    func firstLetterIsYours() {
        let status = Correspondence.status(of: [sent(3)], now: day(7), calendar: calendar)
        #expect(status == .onItsWay(day: 5))
        #expect(status.section == .onItsWay)
    }

    @Test("After 60 days, or once it arrived, it's quiet")
    func quiet() {
        #expect(Correspondence.status(of: [sent(0)], now: day(60), calendar: calendar) == .quiet)
        #expect(Correspondence.status(of: [sent(0)], now: day(59), calendar: calendar) == .onItsWay(day: 60))
        #expect(Correspondence.status(of: [sent(0, arrived: 10)], now: day(12), calendar: calendar) == .quiet)
    }

    @Test("A sent postcard marked as arrived counts as arrived without a date")
    func arrivedWithoutDate() {
        let card = Exchange(direction: .sent, sentDate: day(3), receivedDate: nil, date: day(3), arrived: true)
        #expect(Correspondence.status(of: [card], now: day(5), calendar: calendar) == .quiet)
        #expect(Correspondence.transitDays(card, calendar: calendar) == nil)
    }

    @Test("A letter arriving the day you posted yours still needs an answer")
    func sameDay() {
        #expect(Correspondence.status(of: [sent(10), received(10)], now: day(11), calendar: calendar) == .yourTurn(days: 1))
        #expect(Correspondence.status(of: [received(10), sent(10)], now: day(11), calendar: calendar) == .yourTurn(days: 1))
    }

    @Test("Days in the post need both dates, and the right way round")
    func transit() {
        #expect(Correspondence.transitDays(received(17, sent: 1), calendar: calendar) == 16)
        #expect(Correspondence.transitDays(received(17), calendar: calendar) == nil)
        #expect(Correspondence.transitDays(sent(10, arrived: 4), calendar: calendar) == nil)
    }

    @Test("Average post time rounds, and skips letters without both dates")
    func average() {
        let all = [received(17, sent: 1), sent(20, arrived: 33), received(40), sent(50)]
        #expect(Correspondence.averageTransitDays(all, calendar: calendar) == 15)  // (16 + 13) / 2 = 14.5
        #expect(Correspondence.averageTransitDays([sent(1)], calendar: calendar) == nil)
    }

    @Test("Reply gaps measure from their letter arriving to yours being sent, newest first")
    func replyGaps() {
        let all = [received(1), sent(10), received(30), received(35), sent(44)]
        #expect(Correspondence.replyGaps(all, calendar: calendar).map(\.days) == [9, 9])
        #expect(Correspondence.replyGaps(all, calendar: calendar).map(\.after.date) == [day(44), day(10)])
    }
}

struct LetterTextTests {
    private func line(_ text: String, x: CGFloat, y: CGFloat) -> RecognizedLine {
        RecognizedLine(text: text, box: CGRect(x: x, y: y, width: 0.3, height: 0.04))
    }

    @Test("Lines read top to bottom, then left to right on the same line")
    func order() {
        let lines = [line("world", x: 0.5, y: 0.8), line("third", x: 0.1, y: 0.2), line("Hello", x: 0.1, y: 0.81)]
        #expect(LetterText.pageText(from: lines) == "Hello\nworld\nthird")
    }

    @Test("Blank lines are dropped and pages are separated by a blank line")
    func pages() {
        #expect(LetterText.pageText(from: [line("  ", x: 0, y: 0.5)]) == "")
        #expect(LetterText.transcript(fromPages: ["One", "", "Two"]) == "One\n\nTwo")
    }
}

struct PenPalSortTests {
    private let people: [(name: String, last: Date?)] = [
        ("lena", Date(timeIntervalSince1970: 100)),
        ("Aino", Date(timeIntervalSince1970: 900)),
        ("Zoe", nil),
        ("Kenji", Date(timeIntervalSince1970: 500)),
        ("Bea", nil),
    ]

    private func order(_ sort: PenPalSort) -> [String] {
        sort.sorted(people, name: \.name, lastDate: \.last).map(\.name)
    }

    @Test("Most recent first, with no letters yet last")
    func recent() { #expect(order(.recent) == ["Aino", "Kenji", "lena", "Bea", "Zoe"]) }

    @Test("Longest wait first, with no letters yet still last")
    func longestWait() { #expect(order(.longestWait) == ["lena", "Kenji", "Aino", "Bea", "Zoe"]) }

    @Test("By name, ignoring case")
    func name() { #expect(order(.name) == ["Aino", "Bea", "Kenji", "lena", "Zoe"]) }
}
