import SwiftUI

/// The editable, not-yet-saved state of a freshly scanned postcard.
@MainActor
@Observable
final class ReviewDraft: Identifiable {
    let id = UUID()
    private(set) var front: UIImage
    private(set) var back: UIImage?

    var postcrossingID = ""
    var country = ""
    var date = Date.now
    var message = ""
    var direction: PostcardDirection = .received {
        didSet { refillCountryForDirection() }
    }

    private(set) var isReading = false
    private(set) var isRotating = false
    private(set) var isTrimming = false
    /// True when the back was cropped down to the card; `undoTrim()` puts the edges back.
    private(set) var backWasTrimmed = false
    private var untrimmedBack: UIImage?
    private var backTurnsSinceTrim = 0
    /// The back as scanned, plus how far it has been turned since, so a manual crop
    /// can start from the whole photo even after the auto-trim.
    private var scannedBack: UIImage?
    private var backTurnsSinceScan = 0
    private var hasPrepared = false
    /// Every line read from the side that gets read, kept so a chosen message
    /// area can be applied without running OCR again.
    private(set) var readLines: [RecognizedLine] = []
    /// The message area the user chose, in Vision coordinates; nil means guess.
    private(set) var messageRegion: CGRect?
    /// True once the message came from an area the user chose, so a slower AI reading
    /// that finishes afterwards doesn't replace it.
    private var messageWasChosen = false

    /// Where AI reading stands for this scan (only used when it's turned on in Settings).
    private(set) var aiStatus: AIStatus = .off
    private var aiTask: Task<Void, Never>?

    /// The side whose text gets read: the back, or the front if that's all there is.
    var readImage: UIImage { back ?? front }
    private(set) var idWasDetected = false

    /// What the last OCR pass filled in, so a re-read after rotating the back can
    /// replace its own guesses without touching anything the user typed.
    private var autoFilled = (id: "", country: "", message: "")
    /// The country read from the address, kept so switching to Sent can use it.
    private var addressCountryCode: String?

    init(front: UIImage, back: UIImage?) {
        self.front = front
        self.back = back
    }

    /// First pass after a scan: trim the back down to the card, then read it.
    func prepare() async {
        guard !hasPrepared else { return }
        hasPrepared = true
        scannedBack = back
        if let original = back {
            isTrimming = true
            let trimmed = await Task.detached(priority: .userInitiated) {
                CardTrimmer.trimmed(original)
            }.value
            isTrimming = false
            if let trimmed {
                untrimmedBack = original
                back = trimmed
                backWasTrimmed = true
                backTurnsSinceTrim = 0
            }
        }
        await refreshReading()
    }

    /// Restores the back exactly as scanned (keeping any rotation since), then re-reads it.
    func undoTrim() async {
        guard backWasTrimmed, let original = untrimmedBack else { return }
        let turns = backTurnsSinceTrim
        back = await Task.detached(priority: .userInitiated) {
            ImageProcessing.rotated(original, quarterTurns: turns)
        }.value
        untrimmedBack = nil
        backWasTrimmed = false
        await refreshReading()
    }

    /// OCRs the back (or the front, if only one side was scanned) and fills
    /// any fields the user hasn't already typed into.
    func readText() async {
        guard !isReading else { return }
        isReading = true
        defer { isReading = false }

        let image = back ?? front
        // A new image means any earlier message area no longer lines up.
        messageRegion = nil
        messageWasChosen = false
        let lines = await TextRecognizer.lines(in: image)
        readLines = lines
        let result = PostcrossingParser.parse(lines, isPortrait: ImageProcessing.isPortrait(image))
        addressCountryCode = result.recipientCountryCode

        if isUntouched(postcrossingID, autoFilled.id), let id = result.postcrossingID {
            postcrossingID = id
            autoFilled.id = id
            idWasDetected = true
        }
        if isUntouched(country, autoFilled.country), let name = result.countryName(for: direction) {
            country = name
            autoFilled.country = name
        }
        if isUntouched(message, autoFilled.message), !result.message.isEmpty {
            message = result.message
            autoFilled.message = result.message
        }
    }

    /// On-device OCR first (fast, and the fallback), then the AI reader if one is set up.
    func refreshReading() async {
        await readText()
        guard let reader = AIReader.configured() else {
            aiStatus = .off
            return
        }
        aiTask?.cancel()
        let task = Task { await readWithAI(reader) }
        aiTask = task
        await task.value
    }

    /// Stops an AI reading still under way (and its cost), e.g. when Review closes.
    func cancelReading() {
        aiTask?.cancel()
        aiTask = nil
        // A cancelled read never reports back, so don't leave it showing "Reading".
        if case .reading = aiStatus { aiStatus = .off }
    }

    private func readWithAI(_ reader: AIReader) async {
        let name = reader.provider.title
        aiStatus = .reading(provider: name)
        do {
            let reading = try await reader.read(readImage)
            guard !Task.isCancelled else { return }
            apply(reading)
            aiStatus = .done(provider: name)
        } catch {
            guard !Task.isCancelled else { return }
            aiStatus = .failed(provider: name, message: error.localizedDescription)
        }
    }

    /// Uses the AI's reading for every field the user hasn't typed into.
    /// It replaces on-device guesses, since it's the better reader.
    func apply(_ reading: AIReading) {
        if let code = reading.recipientCountryCode { addressCountryCode = code }
        if let id = reading.postcrossingID, isUntouched(postcrossingID, autoFilled.id) {
            postcrossingID = id
            autoFilled.id = id
            idWasDetected = true
        }
        let code = CardID.countryCode(for: direction, id: reading.postcrossingID ?? postcrossingID, senderCode: reading.countryCode, addressCode: addressCountryCode)
        if let name = code.flatMap(CardID.countryName(for:)), isUntouched(country, autoFilled.country) {
            country = name
            autoFilled.country = name
        }
        if let text = reading.message, !text.isEmpty, !messageWasChosen, isUntouched(message, autoFilled.message) {
            message = text
            autoFilled.message = text
        }
    }

    /// Re-reads the message from just the area the user chose. This is an explicit
    /// request, so it replaces whatever is in the message field.
    func useMessageRegion(_ region: CGRect, message: String) {
        messageRegion = region
        messageWasChosen = true
        self.message = message
        autoFilled.message = message
    }

    /// The country field means the sender for received cards and the recipient for
    /// sent ones, so switching direction swaps an auto-filled country (never a typed one).
    private func refillCountryForDirection() {
        guard isUntouched(country, autoFilled.country) else { return }
        let reading = RecognizedPostcard(
            postcrossingID: postcrossingID.isEmpty ? nil : postcrossingID,
            countryCode: CardID.senderCountryCode(in: postcrossingID),
            message: "",
            recipientCountryCode: addressCountryCode
        )
        let name = reading.countryName(for: direction) ?? ""
        country = name
        autoFilled.country = name
    }

    private func isUntouched(_ value: String, _ autoValue: String) -> Bool {
        value.isEmpty || value == autoValue
    }

    /// Turns one side a quarter turn (positive = clockwise). Rotating the side that
    /// gets read re-runs OCR, since a sideways scan usually reads badly.
    func rotate(_ side: PostcardSide, quarterTurns: Int) async {
        guard !isRotating, let image = side == .front ? front : back else { return }
        isRotating = true
        let turned = await Task.detached(priority: .userInitiated) {
            ImageProcessing.rotated(image, quarterTurns: quarterTurns)
        }.value
        switch side {
        case .front: front = turned
        case .back:
            back = turned
            backTurnsSinceTrim += quarterTurns
            backTurnsSinceScan += quarterTurns
        }
        isRotating = false

        let readsThisSide = side == .back || back == nil
        if readsThisSide { await refreshReading() }
    }

    /// The image the crop screen should start from: for the back, the whole scan
    /// (turned to match), so you can undo an over-eager auto-trim by cropping.
    func cropSource(for side: PostcardSide) async -> UIImage? {
        switch side {
        case .front:
            return front
        case .back:
            guard let scanned = scannedBack else { return back }
            let turns = backTurnsSinceScan
            return await Task.detached(priority: .userInitiated) {
                ImageProcessing.rotated(scanned, quarterTurns: turns)
            }.value
        }
    }

    /// Uses a manually cropped side. Re-reads the text if it's the side that gets read.
    func applyCrop(_ image: UIImage, to side: PostcardSide) async {
        switch side {
        case .front:
            front = image
        case .back:
            back = image
            backWasTrimmed = false
            untrimmedBack = nil
        }
        let readsThisSide = side == .back || back == nil
        if readsThisSide { await refreshReading() }
    }

    /// Set when the card was scanned from a pen pal's screen; it's then filed with them
    /// instead of in the Mailbag.
    var penPal: PenPal?

    /// The card to save. Both scans are encoded off the main actor, so saving doesn't stall the screen.
    func makePostcard() async -> Postcard {
        let maxEdge = ScanSize.current.longEdge
        let (front, back) = (self.front, self.back)
        let encoded = await Task.detached(priority: .userInitiated) { () -> (front: Data?, back: Data?, thumbnail: Data?) in
            (
                ImageProcessing.storageData(for: front, maxDimension: maxEdge),
                back.flatMap { ImageProcessing.storageData(for: $0, maxDimension: maxEdge) },
                ImageProcessing.thumbnailData(for: front)
            )
        }.value
        return Postcard(
            postcrossingID: postcrossingID.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
            country: country.trimmingCharacters(in: .whitespacesAndNewlines),
            date: date,
            message: message.trimmingCharacters(in: .whitespacesAndNewlines),
            direction: direction,
            frontImageData: encoded.front,
            backImageData: encoded.back,
            thumbnailData: encoded.thumbnail
        )
    }
}
