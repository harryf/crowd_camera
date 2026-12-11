import CoreLocation
import Photos

/// Copies a show's finished photos into the Photos library: a folder
/// "Crowd Camera" with one album per show.
enum PhotoAlbum {
    static let folderTitle = "Crowd Camera"

    static func allowed() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return status == .authorized || status == .limited
    }

    /// Saves one finished JPEG and returns its library id.
    static func add(_ jpeg: Data, taken: Date, location: CLLocation?, to album: PHAssetCollection?) async throws -> String {
        var id = ""
        try await PHPhotoLibrary.shared().performChanges {
            let creation = PHAssetCreationRequest.forAsset()
            creation.addResource(with: .photo, data: jpeg, options: nil)
            creation.creationDate = taken
            creation.location = location
            id = creation.placeholderForCreatedAsset?.localIdentifier ?? ""
            if let album, let placeholder = creation.placeholderForCreatedAsset,
               let change = PHAssetCollectionChangeRequest(for: album) {
                change.addAssets([placeholder] as NSArray)
            }
        }
        return id
    }

    /// Removes earlier copies, so saving a show again does not double it.
    /// iOS asks once before it deletes.
    static func remove(_ ids: [String]) async {
        let old = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        guard old.count > 0 else { return }
        try? await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(old) }
    }

    /// The show's album inside the folder; nil if it cannot be made, and
    /// photos then go to the library alone.
    static func album(titled title: String) async -> PHAssetCollection? {
        let named = PHFetchOptions()
        named.predicate = NSPredicate(format: "title = %@", title)
        var folder = folderList()
        if let folder {
            let inside = PHCollection.fetchCollections(in: folder, options: named)
            if let found = inside.firstObject as? PHAssetCollection { return found }
        }
        var albumID: String?
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let make = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
                albumID = make.placeholderForCreatedAssetCollection.localIdentifier
                let folderChange: PHCollectionListChangeRequest?
                if let folder {
                    folderChange = PHCollectionListChangeRequest(for: folder)
                } else {
                    folderChange = PHCollectionListChangeRequest.creationRequestForCollectionList(withTitle: folderTitle)
                }
                folderChange?.addChildCollections([make.placeholderForCreatedAssetCollection] as NSArray)
            }
        } catch {
            return nil
        }
        folder = nil
        guard let albumID else { return nil }
        return PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumID], options: nil).firstObject
    }

    private static func folderList() -> PHCollectionList? {
        let named = PHFetchOptions()
        named.predicate = NSPredicate(format: "title = %@", folderTitle)
        return PHCollectionList.fetchCollectionLists(with: .folder, subtype: .regularFolder, options: named).firstObject
    }
}
