import SwiftUI

/// Everything the cut-out screen needs for one stamp on a saved card (or a new
/// one): the part of the back around it, so the handles are easy to place, and
/// where to start.
struct StampCutout: Identifiable {
    let id = UUID()
    let postcard: Postcard
    /// The stamp being adjusted; nil when adding one.
    let stamp: Stamp?
    /// The part of the back shown, and where it sits on the back (normalized, top-left origin).
    let image: UIImage
    let window: CGRect
    /// Handles to start from, within `image`: the saved cut, else what was found, else nil.
    let start: [CGPoint]?
    /// What the finder outlines here now (a rectangle), for the Auto button.
    let detected: [CGPoint]?
    /// The card's other stamps, within `image`, drawn faintly so they're not cut twice.
    let others: [[CGPoint]]
    let shape: StampShape
    let quarterTurns: Int

    /// Builds the cut-out for one of a card's stamps, or for a new one when `stamp` is nil.
    @MainActor
    static func make(for postcard: Postcard, stamp: Stamp? = nil) async -> StampCutout? {
        guard let data = postcard.backImageData else { return nil }
        let saved = stamp?.screenCorners
        let savedShape = saved == nil ? StampShape.rectangle : (stamp?.shape ?? .rectangle)
        let savedTurns = saved == nil ? 0 : (stamp?.turns ?? 0)
        let others = postcard.sortedStamps.filter { $0 !== stamp }.compactMap(\.screenCorners)
        let prepared = await Task.detached(priority: .userInitiated) { () -> (image: UIImage, window: CGRect, found: [CGPoint]?)? in
            guard let back = UIImage(data: data).map({ ImageProcessing.normalized($0) }),
                  let cg = back.cgImage else { return nil }
            let candidates = StampFinder.findAll(in: back).map(CropGeometry.screenCorners(from:))
            // Adjusting: what the finder sees where this stamp is. Adding: one the card doesn't have yet.
            let found = candidates.first { candidate in
                if let saved { return StampCorners.overlap(candidate, saved) }
                return !others.contains { StampCorners.overlap(candidate, $0) }
            }
            let window = StampCorners.window(around: saved ?? found)
            let rect = CGRect(
                x: window.minX * CGFloat(cg.width), y: window.minY * CGFloat(cg.height),
                width: window.width * CGFloat(cg.width), height: window.height * CGFloat(cg.height)
            ).integral
            return cg.cropping(to: rect).map { (UIImage(cgImage: $0), window, found) }
        }.value
        guard let prepared else { return nil }
        let detected = prepared.found.map { StampCorners.toWindow($0, prepared.window) }
        return StampCutout(
            postcard: postcard,
            stamp: stamp,
            image: prepared.image,
            window: prepared.window,
            start: saved.map { StampCorners.toWindow($0, prepared.window) } ?? detected,
            detected: detected,
            others: others.map { StampCorners.toWindow($0, prepared.window) },
            shape: saved?.count == savedShape.handleCount ? savedShape : .rectangle,
            quarterTurns: savedTurns
        )
    }
}

/// Cut out the stamp: pick its shape, drag the handles onto its edge, turn it
/// upright, and keep it. Laid out like the crop screen.
struct StampCutView: View {
    let cutout: StampCutout
    var onKeep: (_ cut: StampCutter.Cut, _ shape: StampShape, _ points: [CGPoint], _ quarterTurns: Int) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var shape: StampShape = .rectangle
    @State private var points: [CGPoint] = []
    @State private var quarterTurns = 0
    @State private var preview: StampCutter.Cut?
    @State private var isKeeping = false
    @State private var dragOffset: CGPoint?
    @State private var hasLoaded = false

    var body: some View {
        VStack(spacing: 0) {
            topBar
            shapePicker
                .padding(.top, 4)
            GeometryReader { geometry in
                let size = CropGeometry.fittedSize(cutout.image.size, in: geometry.size)
                editor(size: size)
                    .frame(width: size.width, height: size.height)
                    .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
            }
            .padding(28)
            previewRow
            bottomBar
        }
        .background(Palette.night.ignoresSafeArea())
        .task {
            guard !hasLoaded else { return }
            hasLoaded = true
            shape = cutout.shape
            quarterTurns = cutout.quarterTurns
            let start = cutout.start ?? StampCorners.guessInWindow
            points = start.count == shape.handleCount ? start : shape.defaultPoints(around: start)
            await refreshPreview()
        }
    }

    // MARK: Sections

    private var topBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Palette.paper)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Cancel")
            Spacer()
            MonoLabel("Cut out the stamp", color: Palette.paper)
            Spacer()
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var shapePicker: some View {
        HStack(spacing: 6) {
            ForEach(StampShape.allCases, id: \.self) { option in
                let isSelected = option == shape
                Button {
                    choose(option)
                } label: {
                    Text(option.title)
                        .mailbagFont(.caption)
                        .foregroundStyle(isSelected ? Palette.night : Palette.paper)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 34)
                        .background(Capsule().fill(isSelected ? Palette.paper : .clear))
                        .overlay(Capsule().strokeBorder(Palette.paper.opacity(isSelected ? 0 : 0.45), lineWidth: 1))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 16)
    }

    private func editor(size: CGSize) -> some View {
        let screen = points.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
        return ZStack(alignment: .topLeading) {
            Image(uiImage: cutout.image)
                .resizable()
                .frame(width: size.width, height: size.height)
                .accessibilityHidden(true)

            // The card's other stamps, so it's clear which one this is.
            ForEach(cutout.others.indices, id: \.self) { index in
                Path { path in
                    path.addLines(cutout.others[index].map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) })
                    path.closeSubpath()
                }
                .stroke(Palette.paper.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .allowsHitTesting(false)
            }

            if !screen.isEmpty {
                // Dim everything outside the cut.
                Path { path in
                    path.addRect(CGRect(origin: .zero, size: size))
                    path.addPath(outlinePath(screen))
                }
                .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
                .allowsHitTesting(false)

                outlinePath(screen)
                    .stroke(Palette.paper, lineWidth: 2)
                    .allowsHitTesting(false)

                if shape == .round {
                    // The oval sits in the handles' box; show the box faintly so the handles make sense.
                    Path(StampCutter.bounds(of: screen))
                        .stroke(Palette.paper.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .allowsHitTesting(false)
                }
            }

            ForEach(points.indices, id: \.self) { index in
                handle(index, size: size)
                    .position(screen[index])
            }
        }
        .coordinateSpace(.named(Self.editorSpace))
    }

    private func outlinePath(_ screen: [CGPoint]) -> Path {
        if shape == .round { return Path(ellipseIn: StampCutter.bounds(of: screen)) }
        var path = Path()
        path.addLines(screen)
        path.closeSubpath()
        return path
    }

    private static let editorSpace = "stampEditor"

    private func handle(_ index: Int, size: CGSize) -> some View {
        Circle()
            .fill(Palette.paper)
            .overlay(Circle().strokeBorder(Palette.airmailRed, lineWidth: 3))
            .frame(width: 24, height: 24)
            .frame(width: 44, height: 44)
            .contentShape(Circle())
            .gesture(
                // Measured in the editor's fixed space, as on the crop screen.
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.editorSpace))
                    .onChanged { value in
                        guard points.indices.contains(index) else { return }
                        let finger = CGPoint(x: value.location.x / size.width, y: value.location.y / size.height)
                        let offset = dragOffset ?? CropGeometry.offset(from: finger, to: points[index])
                        if dragOffset == nil { dragOffset = offset }
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            points[index] = CropGeometry.dragged(finger: finger, offset: offset)
                        }
                    }
                    .onEnded { _ in
                        dragOffset = nil
                        Task { await refreshPreview() }
                    }
            )
            .accessibilityLabel("Corner \(index + 1) of \(points.count)")
            .accessibilityHint("Drag onto the stamp’s edge")
    }

    /// The stamp as it'll be kept, between the two turn buttons.
    private var previewRow: some View {
        HStack(spacing: 24) {
            turnButton(-1, systemName: "rotate.left", label: "Turn the stamp left")
            Group {
                if let preview {
                    PerforatedStamp(image: preview.image, outline: preview.outline, width: 76)
                } else {
                    Color.clear
                }
            }
            .frame(width: 96, height: 110)
            .accessibilityElement()
            .accessibilityLabel("How the stamp will look")
            turnButton(1, systemName: "rotate.right", label: "Turn the stamp right")
        }
        .padding(.bottom, 4)
    }

    private func turnButton(_ turns: Int, systemName: String, label: String) -> some View {
        Button {
            quarterTurns += turns
            Task { await refreshPreview() }
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Palette.paper)
                .frame(width: 48, height: 48)
                .overlay(Circle().strokeBorder(Palette.paper.opacity(0.5), lineWidth: 1.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var bottomBar: some View {
        VStack(spacing: 12) {
            Button {
                guard let detected = cutout.detected else { return }
                withAnimation(.snappy) {
                    shape = .rectangle
                    points = detected
                    quarterTurns = 0
                }
                Task { await refreshPreview() }
            } label: {
                Label("Auto", systemImage: "wand.and.stars")
            }
            .buttonStyle(OutlineButtonStyle())
            .background(Capsule().fill(Palette.paper))
            .disabled(cutout.detected == nil)
            .opacity(cutout.detected == nil ? 0.4 : 1)

            Button(isKeeping ? "Cutting…" : "Keep this stamp") {
                Task { await keep() }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isKeeping)
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    // MARK: Work

    private func choose(_ option: StampShape) {
        guard option != shape else { return }
        withAnimation(.snappy) {
            points = option.defaultPoints(around: points)
            shape = option
        }
        Task { await refreshPreview() }
    }

    private func makeCut() async -> StampCutter.Cut? {
        let image = cutout.image, shape = shape, points = points, turns = quarterTurns
        return await Task.detached(priority: .userInitiated) {
            StampCutter.cut(image, shape: shape, points: points, quarterTurns: turns)
        }.value
    }

    private func refreshPreview() async {
        preview = await makeCut()
    }

    private func keep() async {
        isKeeping = true
        if let cut = await makeCut() {
            onKeep(cut, shape, points, ((quarterTurns % 4) + 4) % 4)
        }
        isKeeping = false
        dismiss()
    }
}

private struct StampCutoutPresenter: ViewModifier {
    @Binding var cutout: StampCutout?

    func body(content: Content) -> some View {
        content.fullScreenCover(item: $cutout) { cutout in
            StampCutView(cutout: cutout) { cut, shape, points, turns in
                let onBack = StampCorners.fromWindow(points, cutout.window)
                Task {
                    if let stamp = cutout.stamp {
                        await stamp.update(with: cut, shape: shape, corners: onBack, quarterTurns: turns)
                    } else {
                        await cutout.postcard.addStamp(cut, shape: shape, corners: onBack, quarterTurns: turns)
                    }
                }
            }
        }
    }
}

extension View {
    /// Shows the cut-out screen whenever `cutout` is set.
    func stampCutout(_ cutout: Binding<StampCutout?>) -> some View {
        modifier(StampCutoutPresenter(cutout: cutout))
    }
}
