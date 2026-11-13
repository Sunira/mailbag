import SwiftUI
import SwiftData

/// A freshly scanned letter that hasn't been saved yet: its pages (in an order
/// you can change), who it's from or to, and its dates.
@MainActor
@Observable
final class LetterDraft: Identifiable {
    let id = UUID()
    var pages: [UIImage]
    /// In step with `pages`: each page's photo before it was trimmed, or nil when
    /// it wasn't trimmed (or the crop was already undone).
    private(set) var originals: [UIImage?]
    var envelope: [UIImage]

    var penPal: PenPal?
    var direction: PostcardDirection = .received
    var sentDate = Date.now
    /// Received letters often have no readable postmark, so the sent date is optional there.
    var knowsSentDate = false
    var receivedDate = Date.now
    /// Your own letters haven't arrived when you scan them, usually.
    var knowsReceivedDate = true
    var transcript = ""

    private(set) var isReading = false
    private(set) var isSaving = false
    private var pageTexts: [String] = []
    private var autoTranscript = ""

    init(pages: [UIImage], originals: [UIImage?] = [], envelope: [UIImage], penPal: PenPal?, direction: PostcardDirection = .received) {
        self.pages = pages
        self.originals = pages.indices.map { originals.indices.contains($0) ? originals[$0] : nil }
        self.envelope = envelope
        self.penPal = penPal
        setDirection(direction)
    }

    /// Switching to a sent letter starts with today as the posting day and no arrival yet,
    /// and the other way round for a received one.
    func setDirection(_ newDirection: PostcardDirection) {
        direction = newDirection
        switch newDirection {
        case .received:
            knowsSentDate = false
            knowsReceivedDate = true
        case .sent:
            knowsSentDate = true
            knowsReceivedDate = false
        }
    }

    /// Reads every page on the device, so the letter can be searched and skimmed.
    /// Leaves the transcript alone once it has been edited.
    func readPages() async {
        isReading = true
        defer { isReading = false }
        var texts: [String] = []
        for page in pages {
            let lines = await TextRecognizer.lines(in: page)
            texts.append(LetterText.pageText(from: lines))
        }
        pageTexts = texts
        let joined = LetterText.transcript(fromPages: texts)
        if transcript.isEmpty || transcript == autoTranscript {
            transcript = joined
        }
        autoTranscript = joined
    }

    func movePage(at index: Int, by offset: Int) {
        let target = index + offset
        guard pages.indices.contains(index), pages.indices.contains(target) else { return }
        pages.swapAt(index, target)
        originals.swapAt(index, target)
        if pageTexts.indices.contains(index), pageTexts.indices.contains(target) { pageTexts.swapAt(index, target) }
    }

    func removePage(at index: Int) {
        guard pages.indices.contains(index), pages.count > 1 else { return }
        pages.remove(at: index)
        originals.remove(at: index)
        if pageTexts.indices.contains(index) { pageTexts.remove(at: index) }
    }

    func canUndoCrop(at index: Int) -> Bool {
        originals.indices.contains(index) && originals[index] != nil
    }

    /// Puts back the photo as it was before trimming, then reads the pages again,
    /// since the crop may have cut off some of the writing.
    func undoCrop(at index: Int) async {
        guard canUndoCrop(at: index), let original = originals[index] else { return }
        pages[index] = original
        originals[index] = nil
        await readPages()
    }

    var canSave: Bool { penPal != nil && !pages.isEmpty && !isSaving }

    /// Encodes the scans off the main actor, then inserts the letter and its pages
    /// (inserted before they're linked, which SwiftData needs for relationships).
    func saveLetter(in context: ModelContext) async -> Letter? {
        guard let penPal, !pages.isEmpty else { return nil }
        isSaving = true
        defer { isSaving = false }
        let maxEdge = ScanSize.current.longEdge
        let pageImages = pages
        let envelopeImages = envelope
        let encoded = await Task.detached(priority: .userInitiated) { () -> (pages: [(Data?, Data?)], envelope: [Data?]) in
            (
                pageImages.map { (ImageProcessing.storageData(for: $0, maxDimension: maxEdge), ImageProcessing.thumbnailData(for: $0)) },
                envelopeImages.map { ImageProcessing.storageData(for: $0, maxDimension: maxEdge) }
            )
        }.value

        let letter = Letter(
            direction: direction,
            sentDate: knowsSentDate ? sentDate : nil,
            receivedDate: knowsReceivedDate ? receivedDate : nil
        )
        letter.transcript = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        letter.envelopeFrontData = encoded.envelope.first ?? nil
        letter.envelopeBackData = encoded.envelope.dropFirst().first ?? nil
        context.insert(letter)
        letter.penPal = penPal
        for (index, data) in encoded.pages.enumerated() {
            let page = LetterPage(index: index, imageData: data.0, thumbnailData: data.1)
            page.recognizedText = pageTexts.indices.contains(index) ? pageTexts[index] : ""
            context.insert(page)
            page.letter = letter
        }
        try? context.save()
        return letter
    }
}

/// Turning recognized lines into a letter's text. Pure, so it's tested.
enum LetterText {
    /// One page's lines, top to bottom and left to right (Vision's origin is bottom-left).
    static func pageText(from lines: [RecognizedLine]) -> String {
        lines
            .sorted { a, b in
                if abs(a.box.midY - b.box.midY) > min(a.box.height, b.box.height) / 2 {
                    return a.box.midY > b.box.midY
                }
                return a.box.minX < b.box.minX
            }
            .map { $0.text.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    /// All pages, a blank line between them, skipping pages with nothing read.
    static func transcript(fromPages pages: [String]) -> String {
        pages.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}
