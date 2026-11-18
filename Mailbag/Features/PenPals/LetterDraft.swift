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
    /// Set when saving failed; the letter wasn't kept, so Review stays open to try again.
    var saveError: String?
    /// What was read from each page, by the page image itself rather than its position,
    /// so a reading that finishes after pages were moved or removed still lands right.
    /// Only pages still in `pages` are kept, so an identifier is never reused.
    private var textByPage: [ObjectIdentifier: String] = [:]
    private var autoTranscript = ""

    /// Each page's text, in the current page order.
    private var pageTexts: [String] {
        pages.map { textByPage[ObjectIdentifier($0)] ?? "" }
    }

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

    /// How the AI reader (if one is set up in Settings) is getting on.
    private(set) var aiStatus: AIStatus = .off
    private var aiTask: Task<Void, Never>?

    /// Reads every page on the device first (fast, and the fallback), then with the
    /// AI reader chosen in Settings, if there is one. Leaves the transcript alone
    /// once it has been edited.
    func readPages() async {
        aiTask?.cancel()
        isReading = true
        let snapshot = pages
        let texts = await LetterReader.onDevice(snapshot)
        isReading = false
        guard !Task.isCancelled else { return }
        useAutoTexts(texts, for: snapshot)

        guard let reader = AIReader.configured() else {
            aiStatus = .off
            return
        }
        let task = Task { await readWithAI(reader) }
        aiTask = task
        // Closing Review cancels this, and with it the AI requests (and their cost).
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// Stops any AI reading still under way, e.g. when Review is closed.
    func cancelReading() {
        aiTask?.cancel()
        aiTask = nil
        // A cancelled read never reports back, so don't leave it showing "Reading".
        if case .reading = aiStatus { aiStatus = .off }
    }

    /// Every page goes at once; the transcript only changes if all of them were read,
    /// so it never mixes AI and on-device text.
    private func readWithAI(_ reader: AIReader) async {
        let name = reader.provider.title
        aiStatus = .reading(provider: name)
        let snapshot = pages
        do {
            let texts = try await LetterReader.withAI(snapshot, reader: reader)
            guard !Task.isCancelled else { return }
            useAutoTexts(texts, for: snapshot)
            aiStatus = .done(provider: name)
        } catch {
            guard !Task.isCancelled else { return }
            aiStatus = .failed(provider: name, message: error.localizedDescription)
        }
    }

    /// Files a reading of `snapshot` under each page still in the letter (pages may have
    /// been moved or removed while they were being read), then updates the transcript.
    private func useAutoTexts(_ texts: [String], for snapshot: [UIImage]) {
        let current = Set(pages.map(ObjectIdentifier.init))
        for (page, text) in zip(snapshot, texts) where current.contains(ObjectIdentifier(page)) {
            textByPage[ObjectIdentifier(page)] = text
        }
        pagesChanged()
    }

    #if DEBUG
    /// For tests: files a reading of the current pages as if it had just come back.
    func testUseTexts(_ texts: [String]) { useAutoTexts(texts, for: pages) }
    #endif

    /// Keeps the transcript in page order after a reading, a move or a removal,
    /// unless it has been edited, and forgets pages that are gone.
    private func pagesChanged() {
        let current = Set(pages.map(ObjectIdentifier.init))
        textByPage = textByPage.filter { current.contains($0.key) }
        let joined = LetterText.transcript(fromPages: pageTexts)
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
        pagesChanged()
    }

    func removePage(at index: Int) {
        guard pages.indices.contains(index), pages.count > 1 else { return }
        pages.remove(at: index)
        originals.remove(at: index)
        pagesChanged()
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
        pagesChanged()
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
        let texts = pageTexts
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
            page.recognizedText = texts.indices.contains(index) ? texts[index] : ""
            context.insert(page)
            page.letter = letter
        }
        do {
            try context.save()
        } catch {
            // Take it back out, so trying again doesn't save the letter twice.
            context.delete(letter)
            saveError = "The letter wasn’t saved. \(error.localizedDescription) Try again."
            return nil
        }
        return letter
    }
}

/// Reads a letter's pages, one text per page.
enum LetterReader {
    static func onDevice(_ pages: [UIImage]) async -> [String] {
        var texts: [String] = []
        for page in pages {
            let lines = await TextRecognizer.lines(in: page)
            texts.append(LetterText.pageText(from: lines))
        }
        return texts
    }

    /// Pages read at the same time. More than a few at once runs into the
    /// providers' rate limits on smaller accounts.
    static let maxConcurrentPages = 3

    /// A few pages at a time. Throws if any page fails, so a letter is never half AI, half on-device.
    static func withAI(_ pages: [UIImage], reader: AIReader) async throws -> [String] {
        try await withThrowingTaskGroup(of: (Int, String).self) { group in
            var queue = Array(pages.enumerated()).makeIterator()
            for _ in 0..<maxConcurrentPages {
                guard let item = queue.next() else { break }
                group.addTask { (item.offset, try await reader.readLetterPage(item.element)) }
            }
            var texts = Array(repeating: "", count: pages.count)
            for try await (index, text) in group {
                texts[index] = text
                if let item = queue.next() {
                    group.addTask { (item.offset, try await reader.readLetterPage(item.element)) }
                }
            }
            return texts
        }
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
