import Foundation

/// Knows when music is playing: walk-on music, a jingle, the break. Laughs do
/// not start then. The classifier's music reading alone is not enough: with a
/// comedian on a microphone it sits at 0.3 to 0.6 all night. Real music reads
/// high while speech reads low, for seconds on end, so the gate watches slow
/// averages of both.
public struct MusicGate: Sendable {
    /// How slowly the averages move, in seconds.
    public var memory: Double
    /// Music starts when average music is at or over `musicOn` while average
    /// speech is at or under `speechOn`.
    public var musicOn: Double
    public var speechOn: Double
    /// Music is over when average music falls under `musicOff` or average
    /// speech climbs over `speechOff`.
    public var musicOff: Double
    public var speechOff: Double

    /// After music stops, laughs stay held until somebody is talking again
    /// (average speech at or over `talk`), or this many seconds at most.
    /// This keeps the walk-on applause out.
    public var talk: Double
    public var longestHold: Double

    public private(set) var music = 0.0
    public private(set) var speech = 0.0
    public private(set) var playing = false
    private var last: Double?
    private var stoppedAt: Double?

    public init(memory: Double = 8, musicOn: Double = 0.7, speechOn: Double = 0.2,
                musicOff: Double = 0.5, speechOff: Double = 0.4, talk: Double = 0.45, longestHold: Double = 20) {
        self.memory = memory
        self.musicOn = musicOn
        self.speechOn = speechOn
        self.musicOff = musicOff
        self.speechOff = speechOff
        self.talk = talk
        self.longestHold = longestHold
    }

    /// True while music plays and until talk resumes after it.
    public var holding: Bool { playing || stoppedAt != nil }

    /// Takes a reading and says whether laughs are held back.
    public mutating func feed(_ sound: RoomSound) -> Bool {
        if let last {
            let step = max(0, sound.time - last)
            let weight = 1 - exp(-step / memory)
            music += (sound.music - music) * weight
            speech += (sound.speech - speech) * weight
        } else {
            music = sound.music
            speech = sound.speech
        }
        last = sound.time
        if playing {
            if music < musicOff || speech > speechOff {
                playing = false
                stoppedAt = sound.time
            }
        } else if music >= musicOn, speech <= speechOn {
            playing = true
            stoppedAt = nil
        }
        if let stopped = stoppedAt, speech >= talk || sound.time - stopped >= longestHold { stoppedAt = nil }
        return holding
    }
}
