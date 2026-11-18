import SwiftUI
import PhotosUI

/// What starts a letter scan: who it's from or to (if known yet) and which way it went.
struct LetterScanRequest: Identifiable {
    let id = UUID()
    var penPal: PenPal?
    var direction: PostcardDirection = .received
    /// Pick pages from Photos instead of the camera.
    var fromPhotos = false
}

/// The scan → review flow for letters, shared by the Pen pals screen and each pen pal's screen:
/// the scan screen in letter mode (or Photos, where there's no camera), then Review.
private struct LetterScanFlow: ViewModifier {
    @Binding var request: LetterScanRequest?

    @State private var scanning: LetterScanRequest?
    @State private var importing: LetterScanRequest?
    @State private var importItems: [PhotosPickerItem] = []
    @State private var scanned: (LetterScanRequest, LetterScan)?
    @State private var draft: LetterDraft?

    func body(content: Content) -> some View {
        content
            .onChange(of: request?.id) { _, id in
                guard id != nil, let request else { return }
                self.request = nil
                if request.fromPhotos || !DocumentScanner.isSupported {
                    importing = request
                } else {
                    scanning = request
                }
            }
            .fullScreenCover(item: $scanning, onDismiss: beginReview) { request in
                DocumentScanner(onFinishLetter: { scan in
                    scanned = (request, scan)
                    scanning = nil
                }, onCancel: {
                    scanning = nil
                })
            }
            .photosPicker(
                isPresented: Binding { importing != nil } set: { if !$0 && importItems.isEmpty { importing = nil } },
                selection: $importItems,
                maxSelectionCount: 20,
                selectionBehavior: .ordered,
                matching: .images
            )
            .onChange(of: importItems) { _, items in
                guard !items.isEmpty, let request = importing else { return }
                Task { await importPages(items, for: request) }
            }
            .sheet(item: $draft) { draft in
                LetterReviewView(draft: draft)
            }
    }

    private func beginReview() {
        guard let (request, scan) = scanned else { return }
        scanned = nil
        draft = LetterDraft(pages: scan.pages, originals: scan.originals, envelope: scan.envelope, penPal: request.penPal, direction: request.direction)
    }

    /// Photos come in the order they were picked; each is straightened like a camera scan,
    /// but only trimmed when what's found is shaped like a whole page.
    private func importPages(_ items: [PhotosPickerItem], for request: LetterScanRequest) async {
        var pages: [UIImage] = []
        var originals: [UIImage?] = []
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                let (page, original) = await Task.detached(priority: .userInitiated) { () -> (UIImage, UIImage?) in
                    let upright = ImageProcessing.normalized(image)
                    // Kept JPEG-backed, so twenty pages from Photos don't fill memory.
                    guard let trimmed = LetterPageTrimmer.trimmed(upright) else { return (ImageProcessing.compacted(upright), nil) }
                    return (ImageProcessing.compacted(trimmed), ImageProcessing.compacted(upright))
                }.value
                pages.append(page)
                originals.append(original)
            }
        }
        importItems = []
        importing = nil
        guard !pages.isEmpty else { return }
        draft = LetterDraft(pages: pages, originals: originals, envelope: [], penPal: request.penPal, direction: request.direction)
    }
}

extension View {
    /// Runs the letter scan → review flow whenever `request` is set.
    func letterScanFlow(_ request: Binding<LetterScanRequest?>) -> some View {
        modifier(LetterScanFlow(request: request))
    }
}
