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

    @Relationship(deleteRule: .cascade, inverse: \Letter.penPal) var letters: [Letter]? = []
    /// Postcards swapped with this pen pal. These show only on the pen pal's screen.
    /// Deleting a pen pal asks first whether these go back to the Mailbag or are deleted too.
    @Relationship(deleteRule: .nullify, inverse: \Postcard.penPal) var postcards: [Postcard]? = []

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
    var createdAt: Date = Date.now

    var penPal: PenPal?
    @Relationship(deleteRule: .cascade, inverse: \LetterPage.letter) var pages: [LetterPage]? = []
    @Attribute(.externalStorage) var envelopeFrontData: Data?
    @Attribute(.externalStorage) var envelopeBackData: Data?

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
