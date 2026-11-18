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

    /// How the AI reader (if one is set up in Settings) is getting on.
    private(set) var aiStatus: AIStatus = .off
    private var aiTask: Task<Void, Never>?

    /// Reads every page on the device first (fast, and the fallback), then with the
    /// AI reader chosen in Settings, if there is one. Leaves the transcript alone
    /// once it has been edited.
    func readPages() async {
        aiTask?.cancel()
        isReading = true
        let texts = await LetterReader.onDevice(pages)
        isReading = false
        useAutoTexts(texts)

        guard let reader = AIReader.configured() else {
            aiStatus = .off
            return
        }
        let task = Task { await readWithAI(reader) }
        aiTask = task
        await task.value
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
            // Pages may have been moved or removed while they were being read.
            let byPage = Dictionary(zip(snapshot.map(ObjectIdentifier.init), texts), uniquingKeysWith: { a, _ in a })
            useAutoTexts(pages.map { byPage[ObjectIdentifier($0)] ?? "" })
            aiStatus = .done(provider: name)
        } catch {
            guard !Task.isCancelled else { return }
            aiStatus = .failed(provider: name, message: error.localizedDescription)
        }
    }

    private func useAutoTexts(_ texts: [String]) {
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

    /// Every page at once. Throws if any page fails, so a letter is never half AI, half on-device.
    static func withAI(_ pages: [UIImage], reader: AIReader) async throws -> [String] {
        try await withThrowingTaskGroup(of: (Int, String).self) { group in
            for (index, page) in pages.enumerated() {
                group.addTask { (index, try await reader.readLetterPage(page)) }
            }
            var texts = Array(repeating: "", count: pages.count)
            for try await (index, text) in group { texts[index] = text }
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
