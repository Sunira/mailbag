import SwiftUI

/// What the scan screen is collecting.
enum ScanMode: Sendable {
    /// A postcard: the front, then the back.
    case postcard
    /// A letter: any number of pages, plus the envelope's front and back if you like.
    case letter
}

/// The pages and envelope of a scanned letter, each already straightened.
struct LetterScan {
    var pages: [UIImage]
    var envelope: [UIImage]
    /// For each page, the photo before it was trimmed (nil when it wasn't trimmed),
    /// so Review can undo a crop.
    var originals: [UIImage?] = []
}

/// In letter mode, which part of the letter the shutter is collecting.
enum LetterPart: String, CaseIterable, Hashable, Sendable {
    case pages, envelope

    var title: String {
        switch self {
        case .pages: "Pages"
        case .envelope: "Envelope"
        }
    }
}

/// Screen 2 (Scan): a dark viewfinder with corner guides, a Front/Back toggle,
/// a Photo/Color choice and a postmark-style shutter. Nothing is captured until
/// the shutter is pressed. The front is straightened to the card here ("we'll
/// straighten the edges for you"); the back is passed on as photographed so
/// Review can trim it and still offer to undo the trim.
/// Finishes with one or two pages: the front, then the back.
///
/// In letter mode the same screen collects a letter instead: a Pages/Envelope
/// toggle, A4 guides, every page straightened, a filmstrip of the pages so far
/// (tap one to retake it) and a Done button.
struct DocumentScanner: View {
    let mode: ScanMode
    private let onFinishPostcard: ([UIImage]) -> Void
    private let onFinishLetter: (LetterScan) -> Void
    let onCancel: () -> Void

    /// Postcard mode: finishes with the front, then the back if there is one.
    init(onFinish: @escaping ([UIImage]) -> Void, onCancel: @escaping () -> Void) {
        mode = .postcard
        onFinishPostcard = onFinish
        onFinishLetter = { _ in }
        self.onCancel = onCancel
    }

    /// Letter mode: finishes with the pages in order and up to two envelope sides.
    init(onFinishLetter: @escaping (LetterScan) -> Void, onCancel: @escaping () -> Void) {
        mode = .letter
        onFinishPostcard = { _ in }
        self.onFinishLetter = onFinishLetter
        self.onCancel = onCancel
    }

    static var isSupported: Bool { CameraSession.isAvailable }

    /// Envelopes have a front and a back and nothing more.
    private static let envelopeSides = 2

    @AppStorage(AppSettings.scanLook) private var lookRaw = ScanLook.defaultLook.rawValue
    @Environment(\.openURL) private var openURL
    @State private var camera = CameraSession()
    @State private var access: CameraAccess = .checking
    @State private var detectedCard: CardTrimmer.Quad?
    @State private var guides = GuideOrientation()  // follows the card; postcards come both ways
    @State private var side: PostcardSide = .front
    @State private var front: UIImage?
    @State private var isCapturing = false
    @State private var shotCount = 0
    @State private var flashOpacity = 0.0

    // Letter mode
    @State private var part: LetterPart = .pages
    @State private var pages: [UIImage] = []
    /// In step with `pages`: each page's untrimmed photo, or nil if it wasn't trimmed.
    @State private var pageOriginals: [UIImage?] = []
    @State private var envelope: [UIImage] = []
    /// The page being retaken, when one was tapped in the filmstrip.
    @State private var retakingPage: Int?

    private enum CameraAccess { case checking, granted, denied }

    private var guidesArePortrait: Bool { guides.isPortrait }

    /// Long edge over short edge of what's being scanned: A6 postcards, A4 pages, DL envelopes.
    private var guideRatio: CGFloat {
        switch (mode, part) {
        case (.postcard, _): 148.0 / 105.0
        case (.letter, .pages): 297.0 / 210.0
        case (.letter, .envelope): 220.0 / 110.0
        }
    }

    private var look: Binding<ScanLook> {
        Binding {
            ScanLook(rawValue: lookRaw) ?? .defaultLook
        } set: {
            lookRaw = $0.rawValue
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Group {
                switch access {
                case .checking: Color.clear
                case .granted: viewfinder
                case .denied: deniedMessage
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if access == .granted {
                controls
            }
        }
        .background(Palette.night.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sensoryFeedback(.impact(weight: .medium), trigger: shotCount)
        .task {
            if mode == .letter { guides.set(portrait: true) }
            guard await CameraSession.requestAccess() else {
                access = .denied
                return
            }
            access = .granted
            camera.start()
            for await card in camera.detections {
                detectedCard = card
                if let card {
                    guides.update(cardIsPortrait: ViewfinderGeometry.isPortrait(card), at: ProcessInfo.processInfo.systemUptime)
                }
            }
        }
        .onChange(of: part) { _, newPart in
            retakingPage = nil
            guides.set(portrait: newPart == .pages)
        }
        .onDisappear { camera.stop() }
    }

    // MARK: Sections

    private var topBar: some View {
        ZStack {
            switch mode {
            case .postcard:
                NightPillPicker(options: PostcardSide.allCases, selection: $side, title: \.title) { option in
                    option == .front || front != nil
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Side")
            case .letter:
                NightPillPicker(options: LetterPart.allCases, selection: $part, title: \.title)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("What you're scanning")
            }

            HStack {
                Button("Cancel", action: onCancel)
                    .mailbagFont(.label)
                    .foregroundStyle(Palette.paper)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    .buttonStyle(.plain)
                Spacer()
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }

    private var hint: String {
        switch mode {
        case .postcard:
            return side == .front ? "Line up the front of the card" : "Now turn it over"
        case .letter:
            switch part {
            case .pages:
                if let retakingPage { return "Retake page \(retakingPage + 1)" }
                return "Line up page \(pages.count + 1)"
            case .envelope:
                return envelope.isEmpty ? "Line up the envelope" : "Now turn it over"
            }
        }
    }

    private var detectionLabel: String {
        let thing = switch (mode, part) {
        case (.postcard, _): "card"
        case (.letter, .pages): "page"
        case (.letter, .envelope): "envelope"
        }
        return detectedCard == nil ? "Looking for the \(thing)" : "\(thing.capitalized) found"
    }

    private var viewfinder: some View {
        ZStack {
            CameraPreview(session: camera.session, card: detectedCard)

            CornerGuides()
                .stroke(Palette.paper.opacity(detectedCard == nil ? 0.9 : 0.4), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                .aspectRatio(guidesArePortrait ? 1 / guideRatio : guideRatio, contentMode: .fit)
                .padding(24)
                .animation(.easeInOut(duration: 0.2), value: detectedCard == nil)
                .animation(.easeInOut(duration: 0.2), value: guidesArePortrait)
                .animation(.easeInOut(duration: 0.2), value: guideRatio)

            VStack(spacing: 6) {
                Spacer()
                Text(hint)
                    .mailbagFont(.hint)
                    .foregroundStyle(Palette.paper)
                    .multilineTextAlignment(.center)
                MonoLabel(detectionLabel, color: Palette.paper.opacity(0.85))
            }
            .shadow(color: Palette.night.opacity(0.8), radius: 6)
            .padding(.horizontal, 24)
            .padding(.bottom, 20)

            turnGuidesButton
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(12)

            Color.white
                .opacity(flashOpacity)
                .allowsHitTesting(false)

            if isCapturing {
                ProgressView()
                    .controlSize(.large)
                    .tint(Palette.paper)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .padding(.horizontal, 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Viewfinder")
    }

    /// Turns the guides by hand, for when the card isn't being picked up yet.
    /// The next detection takes over again.
    private var turnGuidesButton: some View {
        Button {
            guides.set(portrait: !guidesArePortrait)
        } label: {
            Image(systemName: "rectangle.portrait.rotate")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Palette.paper)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Palette.night.opacity(0.5)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Turn the guides")
        .accessibilityValue(guidesArePortrait ? "Vertical" : "Horizontal")
    }

    private var controls: some View {
        VStack(spacing: 18) {
            NightPillPicker(options: ScanLook.allCases, selection: look, title: \.title)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Look")

            HStack {
                switch mode {
                case .postcard:
                    frontThumbnail
                        .frame(maxWidth: .infinity, alignment: .leading)
                    PostmarkShutter(label: side.title, accessibilityLabel: "Take picture of the \(side.title.lowercased())", isBusy: isCapturing, action: capture)
                    skipBackButton
                        .frame(maxWidth: .infinity, alignment: .trailing)
                case .letter:
                    filmstrip
                        .frame(maxWidth: .infinity, alignment: .leading)
                    PostmarkShutter(label: shutterLabel, accessibilityLabel: "Take picture of the \(shutterLabel.lowercased())", isBusy: isCapturing || !canShoot, action: capture)
                    doneButton
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    private var shutterLabel: String {
        switch part {
        case .pages: "Page \((retakingPage ?? pages.count) + 1)"
        case .envelope: envelope.isEmpty ? "Front" : "Back"
        }
    }

    /// The envelope is full once both sides are in; switch back to Pages to go on.
    private var canShoot: Bool {
        part == .pages || envelope.count < Self.envelopeSides
    }

    @ViewBuilder
    private var frontThumbnail: some View {
        if let front {
            Button {
                side = .front
            } label: {
                Image(uiImage: front)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 56, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.paper.opacity(0.8), lineWidth: 1))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Front scanned")
            .accessibilityHint("Retake the front")
        }
    }

    /// The pages (or envelope sides) taken so far, newest at the end. Tapping a
    /// page retakes it; the context menu removes it.
    private var filmstrip: some View {
        let shots = part == .pages ? pages : envelope
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(shots.enumerated()), id: \.offset) { index, image in
                        filmstripTile(image, index: index)
                            .id(index)
                    }
                }
                .padding(.vertical, 8)
                .padding(.trailing, 8)
            }
            .onChange(of: shots.count) { _, count in
                withAnimation { proxy.scrollTo(count - 1, anchor: .trailing) }
            }
        }
        .frame(height: 72)
    }

    private func filmstripTile(_ image: UIImage, index: Int) -> some View {
        let isRetaking = part == .pages && retakingPage == index
        let name = part == .pages ? "Page \(index + 1)" : (index == 0 ? "Envelope front" : "Envelope back")
        return Button {
            guard part == .pages else { return }
            retakingPage = isRetaking ? nil : index
        } label: {
            ThumbnailImage(image: image, contentMode: .fill)
                .frame(width: 38, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(isRetaking ? Palette.airmailRed : Palette.paper.opacity(0.8), lineWidth: isRetaking ? 2.5 : 1))
                .overlay(alignment: .topTrailing) {
                    Text("\(index + 1)")
                        .mailbagFont(.mono)
                        .foregroundStyle(Palette.card)
                        .frame(minWidth: 18, minHeight: 18)
                        .background(Circle().fill(Palette.airmailRed))
                        .offset(x: 6, y: -6)
                }
                .frame(minWidth: 44, minHeight: 56)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Remove", systemImage: "trash", role: .destructive) { remove(index) }
        }
        .accessibilityLabel(name)
        .accessibilityHint(part == .pages ? (isRetaking ? "Stop retaking this page" : "Retake this page") : "")
        .accessibilityAction(named: "Remove") { remove(index) }
    }

    private var doneButton: some View {
        Button("Done", action: finishLetter)
            .mailbagFont(.label)
            .foregroundStyle(Palette.night)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(Capsule().fill(Palette.paper))
            .contentShape(Capsule())
            .buttonStyle(.plain)
            .disabled(pages.isEmpty || isCapturing)
            .opacity(pages.isEmpty ? 0.4 : 1)
            .accessibilityHint(pages.isEmpty ? "Scan at least one page first" : "Finish with \(pages.count) \(pages.count == 1 ? "page" : "pages")")
    }

    @ViewBuilder
    private var skipBackButton: some View {
        if front != nil, side == .back {
            Button("Skip back") { finish(back: nil) }
                .mailbagFont(.label)
                .foregroundStyle(Palette.paper)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .buttonStyle(.plain)
                .disabled(isCapturing)
        }
    }

    private var deniedMessage: some View {
        VStack(spacing: 16) {
            Text("Mailbag needs the camera to scan \(mode == .postcard ? "postcards" : "letters")")
                .mailbagFont(.hint)
                .foregroundStyle(Palette.paper)
                .multilineTextAlignment(.center)
            Text("Turn on Camera for Mailbag in Settings.")
                .mailbagFont(.body)
                .foregroundStyle(Palette.paper.opacity(0.85))
                .multilineTextAlignment(.center)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.top, 8)
        }
        .padding(32)
    }

    // MARK: Capture

    private func capture() {
        guard !isCapturing, mode == .postcard || canShoot else { return }
        isCapturing = true
        shotCount += 1
        withAnimation(.easeOut(duration: 0.05)) { flashOpacity = 0.7 }
        withAnimation(.easeIn(duration: 0.3).delay(0.05)) { flashOpacity = 0 }

        let capturedSide = side
        let capturedPart = part
        let chosenLook = look.wrappedValue
        // Letter pages and envelopes are always straightened; a postcard's back is left for Review.
        let straighten = mode == .letter || capturedSide == .front
        Task {
            defer { isCapturing = false }
            guard let photo = await camera.capturePhoto() else { return }
            let isLetterPage = mode == .letter && capturedPart == .pages
            let (page, original) = await Task.detached(priority: .userInitiated) { () -> (UIImage, UIImage?) in
                let upright = ImageProcessing.normalized(photo)
                // Letter pages are only trimmed to something shaped like a whole page,
                // and keep the untrimmed photo so Review can undo the crop.
                // Letter pages are kept JPEG-backed, so a long letter doesn't fill memory.
                if isLetterPage {
                    guard let trimmed = LetterPageTrimmer.trimmed(upright) else {
                        return (ImageProcessing.compacted(chosenLook.applied(to: upright)), nil)
                    }
                    return (
                        ImageProcessing.compacted(chosenLook.applied(to: trimmed)),
                        ImageProcessing.compacted(chosenLook.applied(to: upright))
                    )
                }
                let card = straighten ? (CardTrimmer.trimmed(upright) ?? upright) : upright
                return (chosenLook.applied(to: card), nil)
            }.value
            switch mode {
            case .postcard:
                switch capturedSide {
                case .front:
                    front = page
                    side = .back
                case .back:
                    finish(back: page)
                }
            case .letter:
                store(page, original: original, as: capturedPart)
            }
        }
    }

    private func store(_ page: UIImage, original: UIImage?, as capturedPart: LetterPart) {
        switch capturedPart {
        case .pages:
            if let index = retakingPage, pages.indices.contains(index) {
                pages[index] = page
                pageOriginals[index] = original
                retakingPage = nil
            } else {
                pages.append(page)
                pageOriginals.append(original)
            }
        case .envelope:
            guard envelope.count < Self.envelopeSides else { return }
            envelope.append(page)
            // Both sides in: back to the pages, unless there aren't any yet either way.
            if envelope.count == Self.envelopeSides { part = .pages }
        }
    }

    private func remove(_ index: Int) {
        switch part {
        case .pages:
            guard pages.indices.contains(index) else { return }
            pages.remove(at: index)
            pageOriginals.remove(at: index)
            retakingPage = nil
        case .envelope:
            guard envelope.indices.contains(index) else { return }
            envelope.remove(at: index)
        }
    }

    private func finish(back: UIImage?) {
        guard let front else { return }
        camera.stop()
        onFinishPostcard(back.map { [front, $0] } ?? [front])
    }

    private func finishLetter() {
        guard !pages.isEmpty else { return }
        camera.stop()
        onFinishLetter(LetterScan(pages: pages, envelope: envelope, originals: pageOriginals))
    }
}

// MARK: - Pieces

/// The round shutter, drawn like a postmark: a perforated outer ring around an
/// airmail-red disc, with what's being captured written inside.
private struct PostmarkShutter: View {
    let label: String
    let accessibilityLabel: String
    let isBusy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .strokeBorder(Palette.paper, style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                Circle()
                    .fill(Palette.airmailRed)
                    .padding(9)
                Circle()
                    .strokeBorder(Palette.paper.opacity(0.85), lineWidth: 1.5)
                    .padding(15)
                MonoLabel(label, color: Palette.paper)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, 20)
            }
            .frame(width: 84, height: 84)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .opacity(isBusy ? 0.6 : 1)
        .accessibilityLabel(accessibilityLabel)
    }
}

/// The four L-shaped corners that show where to hold the card.
private struct CornerGuides: Shape {
    var length: CGFloat = 28

    func path(in rect: CGRect) -> Path {
        let l = min(length, rect.width / 3, rect.height / 3)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + l))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + l, y: rect.minY))

        path.move(to: CGPoint(x: rect.maxX - l, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + l))

        path.move(to: CGPoint(x: rect.maxX, y: rect.maxY - l))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - l, y: rect.maxY))

        path.move(to: CGPoint(x: rect.minX + l, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - l))
        return path
    }
}

/// `PillPicker` for the dark scan screen: paper on night instead of ink on paper.
private struct NightPillPicker<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String
    var isEnabled: (Option) -> Bool = { _ in true }

    var body: some View {
        HStack(spacing: 8) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button {
                    selection = option
                } label: {
                    Text(title(option))
                        .mailbagFont(.label)
                        .foregroundStyle(isSelected ? Palette.night : Palette.paper)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(isSelected ? Palette.paper : .clear))
                        .overlay(Capsule().strokeBorder(isSelected ? .clear : Palette.paper.opacity(0.35), lineWidth: 1.5))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!isEnabled(option))
                .opacity(isEnabled(option) ? 1 : 0.4)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .animation(.snappy(duration: 0.2), value: selection)
    }
}
