import Foundation

/// How the phone listens. One place, so the Mac lab and the app agree.
public enum ListenSettings {
    public static let windowSeconds = 1.0
    public static let overlap = 0.75
}

/// How easily a laugh sets the camera off. `auto` follows the room.
public enum Sensitivity: String, CaseIterable, Codable, Sendable {
    case auto, low, medium, high

    /// Reaction level that starts a laugh. For `auto` this is only the
    /// starting point; `AutoLevel` moves it.
    public var on: Double {
        switch self {
        case .low: return 0.75
        case .auto, .medium: return 0.55
        case .high: return 0.35
        }
    }
}

/// Turns a stream of room readings into laughs with a start and an end.
/// Pure: no clock, no audio, so it can be tested and replayed.
public struct LaughTrigger: Sendable {
    public enum Event: Equatable, Sendable {
        case started(Double)
        case ended(Double)
    }

    /// Reaction level that starts a laugh.
    public var on: Double
    /// Readings in a row at or above `on` before a laugh counts.
    public var confirm: Int
    /// Quiet time that ends a laugh.
    public var hold: Double
    /// A laugh is cut off after this long, so one long roar gives several.
    public var longest: Double
    /// Rest after a laugh before the next may start.
    public var rest: Double

    private var streak = 0
    private var startedAt: Double?
    private var lastLoud = 0.0
    private var endedAt = -Double.infinity

    public init(on: Double = Sensitivity.medium.on, confirm: Int = 2, hold: Double = 1.0,
                longest: Double = 6.0, rest: Double = 4.0) {
        self.on = on
        self.confirm = confirm
        self.hold = hold
        self.longest = longest
        self.rest = rest
    }

    /// Reaction level under which a laugh is over.
    public var off: Double { on * 0.5 }

    public var isLaughing: Bool { startedAt != nil }

    /// `blocked`: music is playing, so no laugh may start. A laugh already
    /// under way runs to its end.
    public mutating func feed(_ sound: RoomSound, blocked: Bool = false) -> [Event] {
        let level = sound.reaction
        let now = sound.time
        if let began = startedAt {
            if level >= off { lastLoud = now }
            if now - lastLoud >= hold || now - began >= longest {
                startedAt = nil
                endedAt = now
                streak = 0
                return [.ended(now)]
            }
            return []
        }
        streak = level >= on && !blocked ? streak + 1 : 0
        if streak >= confirm, now - endedAt >= rest {
            startedAt = now
            lastLoud = now
            return [.started(now)]
        }
        return []
    }
}
