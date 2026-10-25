import SwiftUI

/// Which image to pick a message area on, and what's already known about it.
struct MessageAreaRequest: Identifiable {
    let id = UUID()
    let image: UIImage
    /// Lines already read from this image; read here if nil.
    let lines: [RecognizedLine]?
    /// A previously chosen area, in Vision's coordinates.
    let region: CGRect?
}

/// Drag a box over the handwritten message. Lines Vision found are outlined, the
/// ones inside the box are highlighted, and a live preview shows what will be read.
struct MessageAreaView: View {
    let request: MessageAreaRequest
    /// The chosen area (Vision coordinates) and the message read from it.
    var onChoose: (_ region: CGRect, _ message: String) -> Void

    @Environment(\.dismiss) private var dismiss

    /// Screen coordinates: normalized, origin top-left.
    @State private var region: CGRect
    @State private var lines: [RecognizedLine]?
    @State private var dragStart: CGRect?

    private let isPortrait: Bool
    private static let minimumSide: CGFloat = 0.08

    init(request: MessageAreaRequest, onChoose: @escaping (_ region: CGRect, _ message: String) -> Void) {
        self.request = request
        self.onChoose = onChoose
        let portrait = ImageProcessing.isPortrait(request.image)
        isPortrait = portrait
        _lines = State(initialValue: request.lines)
        _region = State(initialValue: request.region.map(Self.flipped) ?? Self.defaultRegion(isPortrait: portrait))
    }

    // MARK: Geometry

    /// Vision and the screen use opposite y axes; the same flip converts both ways.
    static func flipped(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: 1 - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Where the message usually is: left half of a landscape back, top half of a portrait one.
    static func defaultRegion(isPortrait: Bool) -> CGRect {
        isPortrait
            ? CGRect(x: 0.05, y: 0.05, width: 0.9, height: 0.45)
            : CGRect(x: 0.04, y: 0.08, width: 0.46, height: 0.84)
    }

    private var visionRegion: CGRect { Self.flipped(region) }

    private var preview: String {
        guard let lines else { return "" }
        return PostcrossingParser.parse(lines, isPortrait: isPortrait, messageRegion: visionRegion).message
    }

    // MARK: Body

    var body: some View {
        VStack(spacing: 0) {
            topBar
            GeometryReader { geometry in
                let size = CropGeometry.fittedSize(request.image.size, in: geometry.size)
                editor(size: size)
                    .frame(width: size.width, height: size.height)
                    .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
            }
            .padding(24)
            previewPanel
            bottomBar
        }
        .background(Palette.night.ignoresSafeArea())
        .task {
            guard lines == nil else { return }
            lines = await TextRecognizer.lines(in: request.image)
        }
    }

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
            MonoLabel("Where’s the message?", color: Palette.paper)
            Spacer()
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func editor(size: CGSize) -> some View {
        let box = CGRect(
            x: region.minX * size.width, y: region.minY * size.height,
            width: region.width * size.width, height: region.height * size.height
        )
        return ZStack(alignment: .topLeading) {
            Image(uiImage: request.image)
                .resizable()
                .frame(width: size.width, height: size.height)
                .accessibilityHidden(true)

            // Outline every line found; highlight the ones that will be read.
            ForEach(Array((lines ?? []).enumerated()), id: \.offset) { _, line in
                let rect = Self.flipped(line.box)
                let included = PostcrossingParser.isInside(line, visionRegion)
                Rectangle()
                    .fill(included ? Palette.success.opacity(0.28) : .clear)
                    .overlay(Rectangle().strokeBorder(included ? Palette.success : Palette.paper.opacity(0.45), lineWidth: 1))
                    .frame(width: rect.width * size.width, height: rect.height * size.height)
                    .offset(x: rect.minX * size.width, y: rect.minY * size.height)
                    .allowsHitTesting(false)
            }

            // Dim outside the chosen area.
            Path { path in
                path.addRect(CGRect(origin: .zero, size: size))
                path.addRect(box)
            }
            .fill(Color.black.opacity(0.45), style: FillStyle(eoFill: true))
            .allowsHitTesting(false)

            // The area itself: drag inside to move it.
            Rectangle()
                .fill(Color.white.opacity(0.001))
                .overlay(Rectangle().strokeBorder(Palette.paper, style: StrokeStyle(lineWidth: 2, dash: [6, 4])))
                .frame(width: box.width, height: box.height)
                .offset(x: box.minX, y: box.minY)
                .gesture(moveGesture(size: size))
                .accessibilityLabel("Message area")
                .accessibilityHint("Drag to move it")

            // Corner handles resize it.
            ForEach(0..<4, id: \.self) { corner in
                handle(corner, size: size)
                    .position(cornerPoint(corner, of: box))
            }
        }
    }

    private func cornerPoint(_ corner: Int, of rect: CGRect) -> CGPoint {
        switch corner {
        case 0: CGPoint(x: rect.minX, y: rect.minY)
        case 1: CGPoint(x: rect.maxX, y: rect.minY)
        case 2: CGPoint(x: rect.maxX, y: rect.maxY)
        default: CGPoint(x: rect.minX, y: rect.maxY)
        }
    }

    private func moveGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let start = dragStart ?? region
                if dragStart == nil { dragStart = start }
                let x = min(1 - start.width, max(0, start.minX + value.translation.width / size.width))
                let y = min(1 - start.height, max(0, start.minY + value.translation.height / size.height))
                region = CGRect(x: x, y: y, width: start.width, height: start.height)
            }
            .onEnded { _ in dragStart = nil }
    }

    private func handle(_ corner: Int, size: CGSize) -> some View {
        Circle()
            .fill(Palette.paper)
            .overlay(Circle().strokeBorder(Palette.airmailBlue, lineWidth: 3))
            .frame(width: 22, height: 22)
            .frame(width: 44, height: 44)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let start = dragStart ?? region
                        if dragStart == nil { dragStart = start }
                        region = Self.resized(start, corner: corner, by: CGSize(
                            width: value.translation.width / size.width,
                            height: value.translation.height / size.height
                        ))
                    }
                    .onEnded { _ in dragStart = nil }
            )
            .accessibilityLabel(["Top-left", "Top-right", "Bottom-right", "Bottom-left"][corner] + " corner of the message area")
    }

    /// Moves one corner, keeping the opposite corner fixed, inside the image and above a minimum size.
    static func resized(_ start: CGRect, corner: Int, by delta: CGSize) -> CGRect {
        var minX = start.minX, minY = start.minY, maxX = start.maxX, maxY = start.maxY
        switch corner {
        case 0: minX += delta.width; minY += delta.height
        case 1: maxX += delta.width; minY += delta.height
        case 2: maxX += delta.width; maxY += delta.height
        default: minX += delta.width; maxY += delta.height
        }
        minX = max(0, min(minX, start.maxX - minimumSide))
        minY = max(0, min(minY, start.maxY - minimumSide))
        maxX = min(1, max(maxX, start.minX + minimumSide))
        maxY = min(1, max(maxY, start.minY + minimumSide))
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private var previewPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            MonoLabel("Will read as", color: Palette.paper.opacity(0.8))
            ScrollView {
                Group {
                    if lines == nil {
                        Text("Reading the card…").foregroundStyle(Palette.inkMuted)
                    } else if preview.isEmpty {
                        Text("No writing in this area yet. Drag the box over the message.").foregroundStyle(Palette.inkMuted)
                    } else {
                        Text(preview).foregroundStyle(Palette.ink)
                    }
                }
                .mailbagFont(.handwriting)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 96)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(Palette.card))
        }
        .padding(.horizontal, 24)
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Button {
                withAnimation(.snappy) { region = Self.defaultRegion(isPortrait: isPortrait) }
            } label: {
                Label("Reset", systemImage: "arrow.counterclockwise")
            }
            .buttonStyle(OutlineButtonStyle())
            .background(Capsule().fill(Palette.paper))

            Button("Use this area") {
                onChoose(visionRegion, preview)
                dismiss()
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(lines == nil)
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }
}
