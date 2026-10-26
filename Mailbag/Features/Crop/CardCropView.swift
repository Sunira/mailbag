import SwiftUI

/// What to crop: one side of a card, starting from this image.
struct CropRequest: Identifiable {
    enum Purpose {
        case card
        /// Cutting the stamp out of part of the back; `start` is where it was found
        /// (screen corners within `image`), if anywhere.
        case stamp(start: [CGPoint]?)
    }

    let id = UUID()
    let side: PostcardSide
    let image: UIImage
    var purpose: Purpose = .card

    var isStamp: Bool {
        if case .stamp = purpose { return true }
        return false
    }
}

/// Manual crop: drag the four corners onto the card's corners. The result is
/// straightened, so a card photographed at an angle comes out square.
/// The same screen cuts a stamp out of the back.
struct CardCropView: View {
    let request: CropRequest
    var onCrop: (UIImage) -> Void
    /// The corners the crop used (normalized screen corners within the request's image).
    var onCorners: (([CGPoint]) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    @State private var corners = CropGeometry.fullFrame
    @State private var detectedCorners: [CGPoint]?
    @State private var preview: UIImage?  // screen-sized copy, so dragging doesn't redraw the full photo
    @State private var isDetecting = true
    @State private var isCropping = false
    /// Finger-to-corner offset (normalized) for the handle being dragged.
    @State private var dragOffset: CGPoint?

    private static let cornerNames = ["Top-left", "Top-right", "Bottom-right", "Bottom-left"]

    var body: some View {
        VStack(spacing: 0) {
            topBar
            GeometryReader { geometry in
                let size = CropGeometry.fittedSize(request.image.size, in: geometry.size)
                editor(size: size)
                    .frame(width: size.width, height: size.height)
                    .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
            }
            .padding(28)  // room for the handles at the image's edges
            hint
            bottomBar
        }
        .background(Palette.night.ignoresSafeArea())
        .task {
            let image = request.image
            preview = await Task.detached(priority: .userInitiated) {
                ImageProcessing.normalized(image, maxDimension: 1600)
            }.value
        }
        .task { await detect() }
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
            .accessibilityLabel("Cancel cropping")
            Spacer()
            MonoLabel(request.isStamp ? "Cut out the stamp" : "Crop the \(request.side.title.lowercased())", color: Palette.paper)
            Spacer()
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func editor(size: CGSize) -> some View {
        let points = corners.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
        return ZStack(alignment: .topLeading) {
            Image(uiImage: preview ?? request.image)
                .resizable()
                .frame(width: size.width, height: size.height)
                .accessibilityHidden(true)

            // Dim everything outside the crop.
            Path { path in
                path.addRect(CGRect(origin: .zero, size: size))
                path.addLines(points)
                path.closeSubpath()
            }
            .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
            .allowsHitTesting(false)

            Path { path in
                path.addLines(points)
                path.closeSubpath()
            }
            .stroke(Palette.paper, lineWidth: 2)
            .allowsHitTesting(false)

            ForEach(corners.indices, id: \.self) { index in
                handle(index, size: size)
                    .position(points[index])
            }
        }
        .coordinateSpace(.named(Self.editorSpace))
    }

    private static let editorSpace = "cropEditor"

    private func handle(_ index: Int, size: CGSize) -> some View {
        Circle()
            .fill(Palette.paper)
            .overlay(Circle().strokeBorder(Palette.airmailRed, lineWidth: 3))
            .frame(width: 24, height: 24)
            .frame(width: 44, height: 44)
            .contentShape(Circle())
            .gesture(
                // Measured in the editor's fixed space: the handle itself moves with the
                // finger, so its own local space would feed the drag back into itself.
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.editorSpace))
                    .onChanged { value in
                        let finger = CGPoint(x: value.location.x / size.width, y: value.location.y / size.height)
                        let offset = dragOffset ?? CropGeometry.offset(from: finger, to: corners[index])
                        if dragOffset == nil { dragOffset = offset }
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            corners[index] = CropGeometry.dragged(finger: finger, offset: offset)
                        }
                    }
                    .onEnded { _ in dragOffset = nil }
            )
            .accessibilityLabel("\(Self.cornerNames[index]) corner")
            .accessibilityHint(request.isStamp ? "Drag onto the stamp’s corner" : "Drag onto the card’s corner")
    }

    private var hint: some View {
        Text(hintText)
            .mailbagFont(.caption)
            .foregroundStyle(Palette.paper.opacity(0.8))
            .frame(minHeight: 24)
    }

    private var hintText: String {
        if request.isStamp { return "Drag the corners onto the stamp’s edge." }
        return isDetecting ? "Looking for the card’s edges…" : "Drag the corners onto the card’s corners."
    }

    private var bottomBar: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    withAnimation(.snappy) { corners = detectedCorners ?? corners }
                } label: {
                    Label("Auto", systemImage: "wand.and.stars")
                }
                .buttonStyle(OutlineButtonStyle())
                .background(Capsule().fill(Palette.paper))
                .disabled(detectedCorners == nil)
                .opacity(detectedCorners == nil ? 0.4 : 1)

                if !request.isStamp {
                    Button {
                        withAnimation(.snappy) { corners = CropGeometry.fullFrame }
                    } label: {
                        Label("Full photo", systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                    .buttonStyle(OutlineButtonStyle())
                    .background(Capsule().fill(Palette.paper))
                }
            }

            Button(isCropping ? "Cropping…" : (request.isStamp ? "Keep this stamp" : "Crop")) {
                Task { await crop() }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isCropping)
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    // MARK: Work

    private func detect() async {
        if case .stamp(let start) = request.purpose {
            // The stamp was searched for already; start from what was found, or a guess.
            isDetecting = false
            detectedCorners = start
            corners = start ?? StampCorners.guessInWindow
            return
        }
        let image = request.image
        let quad = await Task.detached(priority: .userInitiated) {
            CardTrimmer.detectCard(in: image)
        }.value
        isDetecting = false
        guard let quad else { return }
        let found = CropGeometry.screenCorners(from: quad)
        detectedCorners = found
        // Only jump to the detected edges if the user hasn't started dragging.
        if CropGeometry.isFullFrame(corners) {
            withAnimation(.snappy) { corners = found }
        }
    }

    private func crop() async {
        onCorners?(corners)
        if CropGeometry.isFullFrame(corners) {
            onCrop(request.image)
            dismiss()
            return
        }
        isCropping = true
        let image = request.image
        let quad = CropGeometry.quad(fromScreen: corners)
        let result = await Task.detached(priority: .userInitiated) {
            CardTrimmer.crop(image, to: quad)
        }.value
        isCropping = false
        if let result { onCrop(result) }
        dismiss()
    }
}
