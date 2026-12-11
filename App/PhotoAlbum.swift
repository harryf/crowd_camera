import Photos

/// Puts kept photos into one album of the phone's Photos library.
final class PhotoAlbum {
    static let title = "Crowd Camera"
    private var album: PHAssetCollection?

    static func allowed() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return status == .authorized || status == .limited
    }

    func save(_ photo: Data) async throws {
        let album = await findOrMakeAlbum()
        try await PHPhotoLibrary.shared().performChanges {
            let creation = PHAssetCreationRequest.forAsset()
            creation.addResource(with: .photo, data: photo, options: nil)
            if let album, let placeholder = creation.placeholderForCreatedAsset,
               let change = PHAssetCollectionChangeRequest(for: album) {
                change.addAssets([placeholder] as NSArray)
            }
        }
    }

    /// Nil when the album cannot be made; the photo then goes to the library alone.
    private func findOrMakeAlbum() async -> PHAssetCollection? {
        if let album { return album }
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title = %@", Self.title)
        if let found = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options).firstObject {
            album = found
            return found
        }
        var id: String?
        do {
            try await PHPhotoLibrary.shared().performChanges {
                id = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: Self.title)
                    .placeholderForCreatedAssetCollection.localIdentifier
            }
        } catch {
            return nil
        }
        guard let id else { return nil }
        album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject
        return album
    }
}
