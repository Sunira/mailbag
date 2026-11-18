import SwiftUI
import SwiftData

@main
struct MailbagApp: App {
    var body: some Scene {
        WindowGroup {
            CollectionView()
                .saveFailureAlert(Binding { SaveProblems.shared.message } set: { if $0 == nil { SaveProblems.shared.clear() } })
                // The design is drawn on warm paper; a dark palette is a v2 task.
                .preferredColorScheme(.light)
                .tint(Palette.airmailBlue)
        }
        .modelContainer(for: [Postcard.self, Stamp.self, PenPal.self, Letter.self, LetterPage.self, PenPalDetail.self])
    }
}

/// UserDefaults keys shared by the Review and Postcard screens.
enum AppSettings {
    static let saveScansToPhotos = "saveScansToPhotos"
    static let useMailbagAlbum = "useMailbagAlbum"
    /// `AIProvider` raw value. Each provider's model lives under `AIProvider.modelSettingKey`.
    static let aiProvider = "aiProvider"
    /// `ScanSize` raw value.
    static let scanSize = "scanSize"
    /// `ScanLook` raw value: how the scan screen processes each picture.
    static let scanLook = "scanLook"
    /// Whether the Stamps page also shows stamps from cards you sent (off by default).
    static let showSentStamps = "showSentStamps"
}
