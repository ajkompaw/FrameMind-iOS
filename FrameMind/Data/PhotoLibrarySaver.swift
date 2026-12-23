import Foundation
import Photos
import UniformTypeIdentifiers

enum PhotoSaveError: LocalizedError, Sendable {
    case accessDenied
    case albumCreationFailed
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .accessDenied:
            return "Photo library access is off. Enable it in Settings to save captures."
        case .albumCreationFailed:
            return "Couldn't create the FrameMind album in Photos."
        case .saveFailed:
            return "Couldn't save the photo to your library."
        }
    }
}

/// Saves captures into a dedicated "FrameMind" album using only Apple's Photos
/// framework. The user is prompted for access the first time a photo is saved.
enum PhotoLibrarySaver {
    static let albumName = "FrameMind"

    /// A tiny reference box so values written inside Photos' change block can be read
    /// after the asynchronous completion. The block runs to completion before the
    /// completion handler fires, so no lock is required.
    private final class ValueBox<Value>: @unchecked Sendable {
        var value: Value?
    }

    static func save(data: Data, format: CaptureFormat, date: Date = .now) async throws -> String {
        let status = await requestAuthorization()
        guard status == .authorized || status == .limited else {
            throw PhotoSaveError.accessDenied
        }

        let albumID = try await findOrCreateAlbumIdentifier()
        let createdAssetID = ValueBox<String>()
        let timestamp = Int(date.timeIntervalSince1970)
        let filename = "FrameMind-\(timestamp).\(format.fileExtension)"

        try await performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            options.originalFilename = filename
            switch format {
            case .heif: options.uniformTypeIdentifier = UTType.heic.identifier
            case .jpeg: options.uniformTypeIdentifier = UTType.jpeg.identifier
            case .proRAW: options.uniformTypeIdentifier = UTType.dng.identifier
            }
            request.addResource(with: .photo, data: data, options: options)
            createdAssetID.value = request.placeholderForCreatedAsset?.localIdentifier

            let albums = PHAssetCollection.fetchAssetCollections(
                withLocalIdentifiers: [albumID],
                options: nil
            )
            if let album = albums.firstObject,
               let albumRequest = PHAssetCollectionChangeRequest(for: album),
               let placeholder = request.placeholderForCreatedAsset {
                albumRequest.addAssets([placeholder] as NSArray)
            }
        }

        return createdAssetID.value ?? ""
    }

    // MARK: - Photos helpers

    private static func requestAuthorization() async -> PHAuthorizationStatus {
        let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard current == .notDetermined else { return current }
        return await withCheckedContinuation { continuation in
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
                continuation.resume(returning: status)
            }
        }
    }

    private static func findOrCreateAlbumIdentifier() async throws -> String {
        if let existingID = existingAlbumIdentifier() {
            return existingID
        }

        let createdAlbumID = ValueBox<String>()
        try await performChanges {
            let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: albumName)
            createdAlbumID.value = request.placeholderForCreatedAssetCollection.localIdentifier
        }

        guard let identifier = createdAlbumID.value else {
            throw PhotoSaveError.albumCreationFailed
        }
        return identifier
    }

    private static func existingAlbumIdentifier() -> String? {
        let collections = PHAssetCollection.fetchAssetCollections(
            with: .album,
            subtype: .albumRegular,
            options: nil
        )
        let foundID = ValueBox<String>()
        collections.enumerateObjects { collection, _, stop in
            if collection.localizedTitle == albumName {
                foundID.value = collection.localIdentifier
                stop.pointee = true
            }
        }
        return foundID.value
    }

    private static func performChanges(_ block: @escaping @Sendable () -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            PHPhotoLibrary.shared().performChanges(block) { success, error in
                if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: error ?? PhotoSaveError.saveFailed)
                }
            }
        }
    }
}
