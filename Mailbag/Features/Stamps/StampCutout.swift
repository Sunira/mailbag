import SwiftUI

/// The cut-out screen for one saved card's stamp: the crop screen, showing just the
/// part of the back around the stamp so the handles are easy to place.
struct StampCutout: Identifiable {
    let id = UUID()
    let postcard: Postcard
    let request: CropRequest
    /// The part of the back the request's image shows (normalized, top-left origin).
    let window: CGRect

    /// Builds the cut-out for a card, starting from its stamp's corners when known.
    @MainActor
    static func make(for postcard: Postcard) async -> StampCutout? {
        guard let data = postcard.backImageData else { return nil }
        let saved = postcard.stampScreenCorners
        let cut = await Task.detached(priority: .userInitiated) { () -> (image: UIImage, window: CGRect, corners: [CGPoint]?)? in
            guard let back = UIImage(data: data).map({ ImageProcessing.normalized($0) }),
                  let cg = back.cgImage else { return nil }
            // No saved corners (removed, or the back changed): look again, so Auto has somewhere to go.
            let known = saved ?? StampFinder.find(in: back).map(CropGeometry.screenCorners(from:))
            let window = StampCorners.window(around: known)
            let rect = CGRect(
                x: window.minX * CGFloat(cg.width), y: window.minY * CGFloat(cg.height),
                width: window.width * CGFloat(cg.width), height: window.height * CGFloat(cg.height)
            ).integral
            return cg.cropping(to: rect).map { (UIImage(cgImage: $0), window, known) }
        }.value
        guard let cut else { return nil }
        let image = cut.image, window = cut.window
        let start = cut.corners.map { StampCorners.toWindow($0, window) }
        return StampCutout(postcard: postcard, request: CropRequest(side: .back, image: image, purpose: .stamp(start: start)), window: window)
    }
}

private struct StampCutoutPresenter: ViewModifier {
    @Binding var cutout: StampCutout?
    @State private var corners: [CGPoint]?

    func body(content: Content) -> some View {
        content.fullScreenCover(item: $cutout) { cutout in
            CardCropView(request: cutout.request) { stamp in
                let whole = corners.map { StampCorners.fromWindow($0, cutout.window) }
                Task { await cutout.postcard.setStamp(stamp, corners: whole) }
            } onCorners: { picked in
                corners = picked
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
