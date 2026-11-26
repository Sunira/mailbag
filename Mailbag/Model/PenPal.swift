import Foundation
import SwiftData

/// Someone you write letters to. Their letters (and any postcards you swap with
/// them) live on their own screen, away from the postcard collection.
///
/// Like `Postcard`, every stored property has a default so CloudKit sync can be
/// switched on later.
@Model
final class PenPal {
    var name: String = ""
    /// Free text, matched to a country with `CountryCode.code(for:)` like postcards are.
    var country: String = ""
    var address: String = ""
    var notes: String = ""
    var isArchived: Bool = false
    var createdAt: Date = Date.now
    /// `PenPalGender` raw value; "" when not set.
    var genderRaw: String = ""
    /// Their photo, if you've added one. Otherwise a drawn portrait is shown.
    @Attribute(.externalStorage) var photoData: Data?
    /// Which drawn portrait (0–4) to show; -1 lets Mailbag pick one.
    var avatarChoice: Int = -1

    @Relationship(deleteRule: .cascade, inverse: \Letter.penPal) var letters: [Letter]? = []
    /// Postcards swapped with this pen pal. These show only on the pen pal's screen.
    /// Deleting a pen pal asks first whether these go back to the Mailbag or are deleted too.
    @Relationship(deleteRule: .nullify, inverse: \Postcard.penPal) var postcards: [Postcard]? = []
    /// What you've learned about them from their letters: likes, life events, dates.
    @Relationship(deleteRule: .cascade, inverse: \PenPalDetail.penPal) var details: [PenPalDetail]? = []

    init(name: String, country: String, address: String = "", notes: String = "") {
        self.name = name
        self.country = country
        self.address = address
        self.notes = notes
        self.createdAt = .now
    }
}

/// One letter, in or out, with every page scanned (and optionally the envelope).
@Model
final class Letter {
    /// `PostcardDirection` raw value: received from the pen pal, or sent to them.
    var directionRaw: String = PostcardDirection.received.rawValue
    /// Postmark or the day you posted it. Optional for received letters, where it may be unknown.
    var sentDate: Date?
    /// The day it arrived. Optional for sent letters until the pen pal says it arrived.
    var receivedDate: Date?
    /// The whole letter as text, pages in order: typed, read on device, or read by the AI reader.
    var transcript: String = ""
    /// One sentence about the letter, written by the AI reader, shown on the timeline.
    var summary: String = ""
    /// `LetterSummary.fingerprint` of the transcript the summary was written from, so an
    /// edited transcript gets a new summary.
    var summaryFingerprint: String = ""
    var createdAt: Date = Date.now

    var penPal: PenPal?
    @Relationship(deleteRule: .cascade, inverse: \LetterPage.letter) var pages: [LetterPage]? = []
    @Attribute(.externalStorage) var envelopeFrontData: Data?
    @Attribute(.externalStorage) var envelopeBackData: Data?
    /// Profile details found in this letter. They stay on the profile if the letter is deleted.
    @Relationship(deleteRule: .nullify, inverse: \PenPalDetail.letter) var details: [PenPalDetail]? = []

    var direction: PostcardDirection {
        get { PostcardDirection(rawValue: directionRaw) ?? .received }
        set { directionRaw = newValue.rawValue }
    }

    /// The date the letter is filed under: when it arrived for incoming letters, when it was sent for yours.
    var date: Date {
        switch direction {
        case .received: receivedDate ?? sentDate ?? createdAt
        case .sent: sentDate ?? receivedDate ?? createdAt
        }
    }

    var sortedPages: [LetterPage] {
        (pages ?? []).sorted { $0.index < $1.index }
    }

    init(direction: PostcardDirection, sentDate: Date?, receivedDate: Date?) {
        self.directionRaw = direction.rawValue
        self.sentDate = sentDate
        self.receivedDate = receivedDate
        self.createdAt = .now
    }
}

/// One scanned page of a letter. Pages are their own model so a long letter
/// never decodes every scan at once, and so they can be reordered.
@Model
final class LetterPage {
    /// Position in the letter, from 0.
    var index: Int = 0
    @Attribute(.externalStorage) var imageData: Data?
    /// Small JPEG for the timeline and filmstrip.
    var thumbnailData: Data?
    /// What on-device text recognition read from this page.
    var recognizedText: String = ""
    /// Bumped whenever the scan is rotated or replaced, so open screens reload it.
    var imageRevision: Int = 0
    var letter: Letter?

    init(index: Int, imageData: Data?, thumbnailData: Data?) {
        self.index = index
        self.imageData = imageData
        self.thumbnailData = thumbnailData
    }
}

/// Something worth remembering about a pen pal, usually found in one of their letters.
@Model
final class PenPalDetail {
    /// `PenPalDetail.Kind` raw value.
    var kindRaw: String = Kind.preference.rawValue
    var text: String = ""
    /// The date's parts, each 0 when the letter didn't say (birthdays often come without a year).
    var year: Int = 0
    var month: Int = 0
    var day: Int = 0
    var createdAt: Date = Date.now

    var penPal: PenPal?
    /// The letter it came from, if any.
    var letter: Letter?

    enum Kind: String, CaseIterable, Sendable {
        case preference, lifeEvent, date
    }

    var kind: Kind {
        get { Kind(rawValue: kindRaw) ?? .preference }
        set { kindRaw = newValue.rawValue }
    }

    var partialDate: PartialDate {
        get { PartialDate(year: year, month: month, day: day) }
        set { year = newValue.year; month = newValue.month; day = newValue.day }
    }

    init(kind: Kind, text: String, date: PartialDate = PartialDate()) {
        self.kindRaw = kind.rawValue
        self.text = text
        self.year = date.year
        self.month = date.month
        self.day = date.day
        self.createdAt = .now
    }
}

/// A date that may be missing its year, or its day. 0 means not known.
struct PartialDate: Equatable, Sendable {
    var year = 0
    var month = 0
    var day = 0

    var isEmpty: Bool { year == 0 && month == 0 }

    /// "2027-03-14", "2027-03", "2027" or "--03-14" (no year); anything else is no date.
    init?(iso text: String) {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        func number(_ s: String, _ range: ClosedRange<Int>) -> Int? {
            guard let n = Int(s), range.contains(n) else { return nil }
            return n
        }
        switch parts.count {
        case 1:
            guard let y = number(parts[0], 1...9999), parts[0].count == 4 else { return nil }
            self.init(year: y)
        case 2:
            guard let y = number(parts[0], 1...9999), let m = number(parts[1], 1...12) else { return nil }
            self.init(year: y, month: m)
        case 3:
            guard let y = number(parts[0], 1...9999), let m = number(parts[1], 1...12), let d = number(parts[2], 1...31) else { return nil }
            self.init(year: y, month: m, day: d)
        case 4 where parts[0].isEmpty && parts[1].isEmpty:
            guard let m = number(parts[2], 1...12), let d = number(parts[3], 1...31) else { return nil }
            self.init(month: m, day: d)
        default:
            return nil
        }
    }

    init(year: Int = 0, month: Int = 0, day: Int = 0) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// "14 Mar 2027", "Mar 14", "Mar 2027" or "2027", in the user's locale. Nil when empty.
    var formatted: String? {
        let calendar = Calendar(identifier: .gregorian)
        guard year > 0 || month > 0,
              let date = calendar.date(from: DateComponents(year: year > 0 ? year : 2000, month: max(month, 1), day: max(day, 1)))
        else { return nil }
        var style = Date.FormatStyle(date: .omitted, time: .omitted)
        if year > 0 { style = style.year() }
        if month > 0 { style = style.month(.abbreviated) }
        if month > 0, day > 0 { style = style.day() }
        return date.formatted(style)
    }
}
