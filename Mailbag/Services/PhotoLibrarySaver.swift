import Photos
import UIKit

/// Saves postcard scans to the user's photo library.
///
/// Two permission levels, deliberately:
/// - Add-only (default): the lighter prompt. Scans go into the library but can't be
///   put in an album, because add-only access can't read or create albums.
/// - Full access: only requested when the user turns on "Keep them in a Mailbag album".
///   If they grant only limited access, we still save, just without the album.
struct PhotoLibrarySaver {
    static let albumTitle = "Mailbag"

    enum SaveError: LocalizedError {
        case accessDenied
        case albumUnavailable

        var errorDescription: String? {
            switch self {
            case .accessDenied:
                "Mailbag doesn’t have permission to add photos. You can allow it in Settings › Privacy & Security › Photos."
            case .albumUnavailable:
                "The Mailbag album couldn’t be created."
            }
        }
    }

    func save(_ images: [UIImage], toAlbum wantsAlbum: Bool) async throws {
        guard !images.isEmpty else { return }

        let level: PHAccessLevel = wantsAlbum ? .readWrite : .addOnly
        var status = PHPhotoLibrary.authorizationStatus(for: level)
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: level)
        }
        guard status == .authorized || status == .limited else { throw SaveError.accessDenied }

        let albumID: String? = (wantsAlbum && status == .authorized) ? try await mailbagAlbumID() : nil

        try await PHPhotoLibrary.shared().performChanges {
            let placeholders = images.compactMap {
                PHAssetChangeRequest.creationRequestForAsset(from: $0).placeholderForCreatedAsset
            }
            guard
                let albumID,
                let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumID], options: nil).firstObject,
                let albumRequest = PHAssetCollectionChangeRequest(for: album)
            else { return }
            albumRequest.addAssets(placeholders as NSArray)
        }
    }

    private func mailbagAlbumID() async throws -> String {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title == %@", Self.albumTitle)
        if let existing = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options).firstObject {
            return existing.localIdentifier
        }

        let created = IdentifierBox()
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: Self.albumTitle)
            created.value = request.placeholderForCreatedAssetCollection.localIdentifier
        }
        guard let id = created.value else { throw SaveError.albumUnavailable }
        return id
    }
}

/// Carries the new album's identifier out of the `performChanges` block,
/// which runs synchronously before the `await` returns.
private final class IdentifierBox: @unchecked Sendable {
    var value: String?
}
