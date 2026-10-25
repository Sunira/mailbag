import SwiftUI

/// Screen 2 (Scan): a dark viewfinder with corner guides, a Front/Back toggle,
/// a Photo/Color choice and a postmark-style shutter. Nothing is captured until
/// the shutter is pressed. The front is straightened to the card here ("we'll
/// straighten the edges for you"); the back is passed on as photographed so
/// Review can trim it and still offer to undo the trim.
/// Finishes with one or two pages: the front, then the back.
struct DocumentScanner: View {
    var onFinish: ([UIImage]) -> Void
    var onCancel: () -> Void

    static var isSupported: Bool { CameraSession.isAvailable }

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

    private enum CameraAccess { case checking, granted, denied }

    private var guidesArePortrait: Bool { guides.isPortrait }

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
        .onDisappear { camera.stop() }
    }

    // MARK: Sections

    private var topBar: some View {
        ZStack {
            NightPillPicker(options: PostcardSide.allCases, selection: $side, title: \.title) { option in
                option == .front || front != nil
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Side")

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

    private var viewfinder: some View {
        ZStack {
            CameraPreview(session: camera.session, card: detectedCard)

            CornerGuides()
                .stroke(Palette.paper.opacity(detectedCard == nil ? 0.9 : 0.4), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                .aspectRatio(guidesArePortrait ? 105.0 / 148.0 : 148.0 / 105.0, contentMode: .fit)
                .padding(24)
                .animation(.easeInOut(duration: 0.2), value: detectedCard == nil)
                .animation(.easeInOut(duration: 0.2), value: guidesArePortrait)

            VStack(spacing: 6) {
                Spacer()
                Text(side == .front ? "Line up the front of the card" : "Now turn it over")
                    .mailbagFont(.hint)
                    .foregroundStyle(Palette.paper)
                    .multilineTextAlignment(.center)
                MonoLabel(detectedCard == nil ? "Looking for the card" : "Card found", color: Palette.paper.opacity(0.85))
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
        .accessibilityValue(guidesArePortrait ? "Vertical card" : "Horizontal card")
    }

    private var controls: some View {
        VStack(spacing: 18) {
            NightPillPicker(options: ScanLook.allCases, selection: look, title: \.title)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Look")

            HStack {
                frontThumbnail
                    .frame(maxWidth: .infinity, alignment: .leading)
                PostmarkShutter(side: side, isBusy: isCapturing, action: capture)
                skipBackButton
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .padding(.bottom, 12)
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
            Text("Mailbag needs the camera to scan postcards")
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
        guard !isCapturing else { return }
        isCapturing = true
        shotCount += 1
        withAnimation(.easeOut(duration: 0.05)) { flashOpacity = 0.7 }
        withAnimation(.easeIn(duration: 0.3).delay(0.05)) { flashOpacity = 0 }

        let capturedSide = side
        let chosenLook = look.wrappedValue
        Task {
            defer { isCapturing = false }
            guard let photo = await camera.capturePhoto() else { return }
            let page = await Task.detached(priority: .userInitiated) {
                let upright = ImageProcessing.normalized(photo)
                let card = capturedSide == .front ? (CardTrimmer.trimmed(upright) ?? upright) : upright
                return chosenLook.applied(to: card)
            }.value
            switch capturedSide {
            case .front:
                front = page
                side = .back
            case .back:
                finish(back: page)
            }
        }
    }

    private func finish(back: UIImage?) {
        guard let front else { return }
        camera.stop()
        onFinish(back.map { [front, $0] } ?? [front])
    }
}

// MARK: - Pieces

/// The round shutter, drawn like a postmark: a perforated outer ring around an
/// airmail-red disc, with the side being captured written inside.
private struct PostmarkShutter: View {
    let side: PostcardSide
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
                MonoLabel(side.title, color: Palette.paper)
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
        .accessibilityLabel("Take picture of the \(side.title.lowercased())")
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
