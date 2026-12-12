import Foundation

/// A show's notes for learning: what the app weighed, what it did, what it
/// turned down, and what the person thought of the result afterwards. The
/// app writes them, the lab reads them. Nothing here changes a show.
public enum Study {
    /// Seconds between two small pictures of the room.
    public static let stillEvery = 5.0
    /// Longest side of those pictures, and of the copy kept of every shot.
    public static let stillSide = 480.0
    public static let shotSide = 1280
    /// A show without photos keeps its notes when it ran this long.
    public static let worthKeeping = 300.0

    /// The first line of a show's sound file. The first five columns are
    /// the lab's own, so `camlab replay` reads the file as it is.
    public static let soundHeader = "time,laugh,cheer,speech,music,line,held,moving,laughing,clock"

    public static func soundRow(_ sound: RoomSound, line: Double, held: Bool, moving: Bool, laughing: Bool, clock: String) -> String {
        func three(_ x: Double) -> String { "\((x * 1000).rounded() / 1000)" }
        return [three(sound.time), three(sound.laugh), three(sound.cheer), three(sound.speech), three(sound.music),
                three(line), held ? "1" : "0", moving ? "1" : "0", laughing ? "1" : "0", clock].joined(separator: ",")
    }

    /// One reading of a show's sound file.
    public struct Heard: Sendable, Equatable {
        public var sound: RoomSound
        public var line: Double
        public var held: Bool
        public var moving: Bool
        public var laughing: Bool
        public var clock: String

        public init(sound: RoomSound, line: Double, held: Bool = false, moving: Bool = false, laughing: Bool = false, clock: String = "") {
            self.sound = sound; self.line = line; self.held = held; self.moving = moving; self.laughing = laughing; self.clock = clock
        }
    }

    public static func heard(_ csv: String) -> [Heard] {
        csv.split(separator: "\n").dropFirst().compactMap { row in
            let f = row.split(separator: ",", omittingEmptySubsequences: false)
            guard f.count >= 9 else { return nil }
            func n(_ i: Int) -> Double { Double(f[i]) ?? 0 }
            return Heard(sound: RoomSound(time: n(0), laugh: n(1), cheer: n(2), speech: n(3), music: n(4)),
                         line: n(5), held: f[6] == "1", moving: f[7] == "1", laughing: f[8] == "1",
                         clock: f.count > 9 ? String(f[9]) : "")
        }
    }

    /// A swell that came close to the line and set nothing off.
    public struct NearMiss: Sendable, Equatable {
        public var time: Double
        public var clock: String
        public var peak: Double
        public var line: Double
    }

    /// Swells of at least `share` of the line, for two readings or more,
    /// with no laugh within `apart` seconds either side and no music.
    public static func nearMisses(_ rows: [Heard], share: Double = 0.75, apart: Double = 5) -> [NearMiss] {
        let laughs = rows.filter(\.laughing).map(\.sound.time)
        var found: [NearMiss] = []
        var run: [Heard] = []
        func close() {
            defer { run = [] }
            guard run.count >= 2, let first = run.first, let last = run.last,
                  let top = run.max(by: { $0.sound.reaction < $1.sound.reaction }) else { return }
            if laughs.contains(where: { $0 >= first.sound.time - apart && $0 <= last.sound.time + apart }) { return }
            found.append(NearMiss(time: first.sound.time, clock: first.clock, peak: top.sound.reaction, line: top.line))
        }
        for row in rows {
            if !row.laughing, !row.held, !row.moving, row.sound.reaction >= row.line * share { run.append(row) } else { close() }
        }
        close()
        return found
    }

    /// One line of a show's log.
    public struct Event {
        public var kind: String
        public var at: String
        public var fields: [String: Any]

        public func text(_ key: String) -> String? { fields[key] as? String }
        public func number(_ key: String) -> Double? { (fields[key] as? NSNumber)?.doubleValue }
        public func texts(_ key: String) -> [String] { fields[key] as? [String] ?? [] }
        public func numbers(_ key: String) -> [Double] { (fields[key] as? [NSNumber])?.map(\.doubleValue) ?? [] }
    }

    public static func events(_ log: String) -> [Event] {
        log.split(separator: "\n").compactMap { line in
            guard let fields = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let kind = fields["kind"] as? String else { return nil }
            return Event(kind: kind, at: fields["at"] as? String ?? "", fields: fields)
        }
    }

    /// What became of one kept photo.
    public struct Fate: Sendable, Equatable {
        public var id: String
        public var score: Double
        /// What set the camera off: laugh, gesture, steady or hand.
        public var cue: String
        /// Weeded by the app to stay within its allowance.
        public var pruned = false
        /// Deleted by hand in the review.
        public var deleted = false
        public var liked = false
        public var shared = false

        /// Still in the show.
        public var stayed: Bool { !pruned && !deleted }
    }

    /// Follows every photo the log says was kept through the rest of the log.
    public static func fates(_ events: [Event]) -> [Fate] {
        var fates: [Fate] = []
        var place: [String: Int] = [:]
        func each(_ ids: [String], _ change: (inout Fate) -> Void) {
            for id in ids { if let i = place[id] { change(&fates[i]) } }
        }
        for event in events {
            switch event.kind {
            case "burst":
                let ids = event.texts("ids"), scores = event.numbers("kept_scores")
                for (i, id) in ids.enumerated() where place[id] == nil {
                    place[id] = fates.count
                    fates.append(Fate(id: id, score: i < scores.count ? scores[i] : 0, cue: event.text("cue") ?? "laugh"))
                }
            case "hand":
                if let id = event.text("id"), place[id] == nil {
                    place[id] = fates.count
                    fates.append(Fate(id: id, score: event.number("score") ?? 0, cue: "hand"))
                }
            case "pruned": each(event.texts("ids")) { $0.pruned = true }
            case "deleted": each(event.texts("ids")) { $0.deleted = true }
            case "liked": each(event.texts("ids")) { $0.liked = true }
            case "unliked": each(event.texts("ids")) { $0.liked = false }
            case "shared": each(event.texts("ids")) { $0.shared = true }
            default: break
            }
        }
        return fates
    }

    /// Does the score agree with the person? Of all pairs of one photo they
    /// wanted and one they threw out, the share where the wanted one scored
    /// higher. 0.5 is a coin, 1 is full agreement. Nil without such pairs.
    public static func agreement(wanted: [Double], unwanted: [Double]) -> Double? {
        guard !wanted.isEmpty, !unwanted.isEmpty else { return nil }
        var right = 0.0
        for good in wanted {
            for bad in unwanted { right += good > bad ? 1 : (good == bad ? 0.5 : 0) }
        }
        return right / Double(wanted.count * unwanted.count)
    }

    /// How often each value of `key` turns up in events of one kind.
    public static func tally(_ events: [Event], kind: String, by key: String) -> [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        for event in events where event.kind == kind { counts[event.text(key) ?? "?", default: 0] += 1 }
        return counts.map { (name: $0.key, count: $0.value) }.sorted { $0.count == $1.count ? $0.name < $1.name : $0.count > $1.count }
    }
}

/// Notices a laugh that would have started had nothing held it back.
/// A second trigger hears the same room with nothing blocked; where it
/// starts and the real one does not, the reason is worth a line in the log.
public struct Passed: Sendable {
    private var shadow = LaughTrigger()

    public init() {}

    /// `reason`: what blocks the real trigger right now, nil for nothing.
    /// `started`: the real trigger began a laugh on this reading.
    /// `laughing`: the real trigger is inside a laugh.
    public mutating func feed(_ sound: RoomSound, on: Double, reason: String?, started: Bool, laughing: Bool) -> String? {
        shadow.on = on
        var would = false
        for case .started in shadow.feed(sound) { would = true }
        guard would, !started, !laughing else { return nil }
        return reason
    }
}
