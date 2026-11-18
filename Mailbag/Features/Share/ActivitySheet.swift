import SwiftUI
import UIKit

/// What the share sheet is about to send.
struct SharedImages: Identifiable {
    let id = UUID()
    let images: [UIImage]
}

/// The system share sheet; SwiftUI's `ShareLink` can't be fed an image rendered on tap.
struct ActivitySheet: UIViewControllerRepresentable {
    let items: [UIImage]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
