import Foundation

/// Learns the room. Every room and every half of a show sounds different: a
/// cold crowd gives weak readings, a warm one strong readings all the time.
/// AutoLevel sets the trigger line so that about the same share of the recent
/// past counts as "a laugh worth a photo", inside safe limits.
public struct AutoLevel: Sendable {
    /// Share of recent readings that should sit above the line.
    public var share: Double
    /// How far back "recent" goes, in seconds.
    public var memory: Double
    /// Listening time before the line first moves.
    public var warmUp: Double
    /// The line never leaves this range: under `floor` it is not laughter,
    /// over `ceiling` real roars would be missed.
    public var floor: Double
    public var ceiling: Double

    public private(set) var line: Double
    private var readings: [(time: Double, level: Double)] = []
    private var first: Double?
    private var lastUpdate = -Double.infinity

    public init(start: Double = Sensitivity.auto.on, share: Double = 0.06, memory: Double = 600,
                warmUp: Double = 120, floor: Double = 0.30, ceiling: Double = 0.80) {
        self.line = start
        self.share = share
        self.memory = memory
        self.warmUp = warmUp
        self.floor = floor
        self.ceiling = ceiling
    }

    /// True until enough of the room has been heard.
    public var isWarmingUp: Bool {
        guard let first, let last = readings.last?.time else { return true }
        return last - first < warmUp
    }

    /// Takes a reading and returns the current line.
    public mutating func feed(_ sound: RoomSound) -> Double {
        if first == nil { first = sound.time }
        readings.append((sound.time, sound.reaction))
        if let cut = readings.firstIndex(where: { sound.time - $0.time <= memory }), cut > 0 {
            readings.removeFirst(cut)
        }
        guard !isWarmingUp, sound.time - lastUpdate >= 5 else { return line }
        lastUpdate = sound.time
        let sorted = readings.map(\.level).sorted()
        let index = min(sorted.count - 1, Int(Double(sorted.count) * (1 - share)))
        let wanted = min(ceiling, max(floor, sorted[index]))
        // Move a third of the way each time: steady, but a hot second half
        // is followed within a minute.
        line += (wanted - line) / 3
        return line
    }
}
