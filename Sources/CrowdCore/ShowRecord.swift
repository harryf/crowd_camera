import CoreGraphics
import Foundation

/// A face as kept in a show's index: where it is and what it is worth.
public struct FaceBox: Codable, Sendable, Equatable {
    public var x, y, w, h: Double
    public var worth: Double

    public init(x: Double, y: Double, w: Double, h: Double, worth: Double) {
        self.x = x; self.y = y; self.w = w; self.h = h; self.worth = worth
    }

    public init(_ face: ScoredFace) {
        self.init(x: face.box.minX, y: face.box.minY, w: face.box.width, h: face.box.height, worth: face.worth)
    }

    /// Box in the photo, 0 to 1, origin top left.
    public var rect: CGRect { CGRect(x: x, y: y, width: w, height: h) }
}

/// How a photo is finished after the show.
public struct Look: Codable, Sendable, Equatable {
    public enum Preset: String, Codable, CaseIterable, Sendable {
        case club, clean, mono, none

        public var title: String {
            switch self {
            case .club: return "Club"
            case .clean: return "Clean"
            case .mono: return "Black and white"
            case .none: return "Untouched"
            }
        }
    }

    public var preset: Preset
    /// 0 to 1: how much of the preset is applied.
    public var strength: Double
    /// Crop in on the laughing faces.
    public var crop: Bool
    /// Extra brightness in stops, on top of what the faces ask for.
    public var exposure: Double

    public init(preset: Preset = .club, strength: Double = 0.7, crop: Bool = true, exposure: Double = 0) {
        self.preset = preset
        self.strength = strength
        self.crop = crop
        self.exposure = exposure
    }
}

/// One kept photo of a show.
public struct PhotoRecord: Codable, Identifiable, Sendable, Equatable {
    /// File name without extension.
    public var id: String
    /// Which laugh of the show, 0 for a photo taken by hand.
    public var laugh: Int
    public var taken: Date
    public var score: Double
    public var laughing: Int
    public var faces: [FaceBox]
    /// The show's look unless this photo has its own.
    public var look: Look?

    public init(id: String, laugh: Int, taken: Date, score: Double, laughing: Int, faces: [FaceBox], look: Look? = nil) {
        self.id = id; self.laugh = laugh; self.taken = taken; self.score = score
        self.laughing = laughing; self.faces = faces; self.look = look
    }

    public var byHand: Bool { laugh == 0 }
}

/// A show's index, saved as show.json in the show's folder.
public struct ShowRecord: Codable, Identifiable, Sendable, Equatable {
    /// Folder name, like 2026-12-11_2000.
    public var id: String
    public var started: Date
    public var ended: Date?
    /// Venue or street, from the phone's location.
    public var place: String?
    public var latitude: Double?
    public var longitude: Double?
    public var look: Look
    public var photos: [PhotoRecord]
    public var laughs: Int
    /// Photo id to the Photos library id it was saved as.
    public var saved: [String: String]

    public init(id: String, started: Date) {
        self.id = id; self.started = started; self.look = Look(); self.photos = []
        self.laughs = 0; self.saved = [:]
    }

    /// Name of the show's album in Photos.
    public var albumTitle: String {
        let day = DateFormatter()
        day.dateFormat = "yyyy-MM-dd"
        return [day.string(from: started), place].compactMap { $0 }.joined(separator: " ")
    }

    public func look(for photo: PhotoRecord) -> Look { photo.look ?? look }
}

/// Keeps a show inside its photo allowance.
public enum Budget {
    /// Ids to delete so that at most `limit` photos stay: weakest first,
    /// never a photo taken by hand.
    public static func over(_ photos: [PhotoRecord], limit: Int) -> [String] {
        let extra = photos.count - limit
        guard extra > 0 else { return [] }
        return photos.filter { !$0.byHand }
            .sorted { $0.score == $1.score ? $0.taken < $1.taken : $0.score < $1.score }
            .prefix(extra).map(\.id)
    }
}
