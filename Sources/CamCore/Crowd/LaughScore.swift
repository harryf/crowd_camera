import Foundation

/// One reading of the room from Apple's sound classifier, reduced to what the
/// camera cares about.
public struct RoomSound: Equatable, Sendable {
    /// Seconds since listening began.
    public var time: Double
    /// Strongest of the laughter classes, 0 to 1.
    public var laugh: Double
    /// Strongest of applause, cheering and clapping, 0 to 1.
    public var cheer: Double
    /// Confidence that somebody is speaking, 0 to 1.
    public var speech: Double
    /// Strongest of the music classes, 0 to 1.
    public var music: Double

    public init(time: Double, laugh: Double, cheer: Double, speech: Double, music: Double = 0) {
        self.time = time
        self.laugh = laugh
        self.cheer = cheer
        self.speech = speech
        self.music = music
    }

    public static let laughClasses = ["laughter", "belly_laugh", "giggling", "chuckle_chortle", "snicker"]
    public static let cheerClasses = ["applause", "cheering", "clapping"]
    public static let musicClasses = ["music", "singing"]

    /// Builds a reading from the classifier's label to confidence table.
    public init(time: Double, confidences: [String: Double]) {
        func best(_ names: [String]) -> Double { names.compactMap { confidences[$0] }.max() ?? 0 }
        self.init(time: time,
                  laugh: best(Self.laughClasses),
                  cheer: best(Self.cheerClasses),
                  speech: confidences["speech"] ?? 0,
                  music: best(Self.musicClasses))
    }

    /// The single number the trigger watches. Laughter counts in full;
    /// applause counts for less, because clapping faces are plainer.
    public var reaction: Double { max(laugh, cheer * 0.7) }
}
