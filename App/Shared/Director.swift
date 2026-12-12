import Foundation
import ImageIO

/// The part of a show that differs by mode. `Show` runs the evening: the
/// buttons, the countdown, listening, motion, the battery and the shelf.
/// The director answers the questions that depend on what the camera looks
/// at: how far to zoom in, and which photos of a burst are worth keeping.
/// One per mode, in the mode's own folder under `App/`.
@MainActor
protocol Director: AnyObject {
    var mode: Mode { get }
    /// How many people the director tells apart so far, for the log.
    var people: Int { get }
    /// What was learned about the picture no longer holds: a new show, the
    /// end of a pause, or the phone in a new place. `photos` is what the
    /// show already has.
    func reset(after photos: [PhotoRecord])
    /// Looks through the camera for a while and says how far to zoom in.
    func frame(with camera: Camera) async -> (zoom: Double, faces: Int)
    /// Judges one photo taken by hand.
    func judge(_ photo: Data) async -> ScoredShot
    /// Judges the photos of one burst and says which to keep, at most `keep`.
    /// `have` is what the show has kept so far.
    func choose(from photos: [Data], zoom: Double, have: [PhotoRecord], keep: Int) async -> Verdict
}

/// A burst as judged: every shot's score, and the ones to keep.
struct Verdict {
    var shots: [ScoredShot]
    var picks: [BurstPicker.Pick]
}

enum Directors {
    /// The director for a mode. A mode that is not built yet gets the
    /// crowd's, and `Mode.ready` keeps such a mode from being started.
    @MainActor static func make(_ mode: Mode) -> Director {
        switch mode {
        case .crowd, .comedian: return CrowdDirector()
        }
    }
}

enum Shot {
    /// A smaller copy of a photo with its rotation applied.
    nonisolated static func small(_ photo: Data, side: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(photo as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
