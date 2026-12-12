import CoreGraphics
import Foundation
import Vision

/// A face as a few measures, all in the face's own units so that near and
/// far compare. It says how much a face is doing, not what it feels and
/// not whose it is.
public struct Mien: Sendable, Equatable {
    /// Inner lips' height over the mouth's width.
    public var open: Double
    /// The mouth's width as a part of the face box.
    public var wide: Double
    /// Eyebrows over the eyes, as a part of the face box.
    public var brow: Double
    /// An eye's height over its width.
    public var eye: Double
    /// Head cocked to a side, in radians.
    public var roll: Double

    public init(open: Double, wide: Double, brow: Double, eye: Double, roll: Double = 0) {
        self.open = open; self.wide = wide; self.brow = brow; self.eye = eye; self.roll = roll
    }

    /// A face at rest when nothing is known of this person. First guesses,
    /// from the few faces measured so far.
    public static let rest = Mien(open: 0.06, wide: 0.36, brow: 0.085, eye: 0.3)

    private static func ramp(_ x: Double, from: Double, to: Double) -> Double {
        min(1, max(0, (x - from) / (to - from)))
    }

    /// The parts of `lively`, by name, for the log. Without this person's
    /// own face at rest the brows and eyes count half: they differ too
    /// much from one face to the next to be read against a stock face.
    public func parts(against own: Mien? = nil) -> [String: Double] {
        let neutral = own ?? .rest
        let sure = own == nil ? 0.5 : 1.0
        return ["mouth": Mien.ramp(open - neutral.open, from: 0.1, to: 0.38),
         "grin": Mien.ramp(wide / max(0.01, neutral.wide) - 1, from: 0.1, to: 0.35),
         "brows": Mien.ramp(abs(brow - neutral.brow) / max(0.01, neutral.brow), from: 0.2, to: 0.6) * sure,
         // Wide only: eyes closing is a blink far more often than a laugh.
         "eyes": Mien.ramp((eye - neutral.eye) / max(0.01, neutral.eye), from: 0.3, to: 0.8) * sure,
         "tilt": Mien.ramp(abs(roll), from: 0.17, to: 0.45) * 0.6]
    }

    /// 0 to 1: how far the face is from this person's face at rest. A
    /// mouth wide open, a grin, brows up or drawn down, eyes wide, a
    /// cocked head. The strongest counts in full, the
    /// next two a little.
    public func lively(against neutral: Mien? = nil) -> Double {
        let sorted = parts(against: neutral).values.sorted(by: >)
        return min(1, sorted[0] + 0.3 * sorted[1] + 0.15 * sorted[2])
    }

    /// Eyes closed, or nearly: a blink, or a look down at the floor.
    public func shut(against own: Mien? = nil) -> Bool { eye < 0.6 * (own ?? .rest).eye }

    /// Reads a face Vision found with landmarks. Nil when the landmarks
    /// are missing.
    public static func read(_ face: VNFaceObservation) -> Mien? {
        guard let marks = face.landmarks,
              let inner = marks.innerLips?.normalizedPoints, inner.count >= 4,
              let outer = marks.outerLips?.normalizedPoints, outer.count >= 4 else { return nil }
        let roll = CGFloat(truncating: face.roll ?? 0)
        let c = cos(-roll), s = sin(-roll)
        func level(_ points: [CGPoint]) -> [CGPoint] { points.map { CGPoint(x: $0.x * c - $0.y * s, y: $0.x * s + $0.y * c) } }
        func span(_ v: [CGFloat]) -> CGFloat { (v.max() ?? 0) - (v.min() ?? 0) }
        func mean(_ v: [CGFloat]) -> CGFloat { v.isEmpty ? 0 : v.reduce(0, +) / CGFloat(v.count) }
        let i = level(inner), o = level(outer)
        let width = span(o.map(\.x))
        guard width > 0 else { return nil }

        var brows: [Double] = [], eyes: [Double] = []
        for (brow, eye) in [(marks.leftEyebrow, marks.leftEye), (marks.rightEyebrow, marks.rightEye)] {
            guard let eye = eye?.normalizedPoints, eye.count >= 4 else { continue }
            let e = level(eye)
            let across = span(e.map(\.x))
            if across > 0 { eyes.append(Double(span(e.map(\.y)) / across)) }
            if let brow = brow?.normalizedPoints, brow.count >= 2 {
                brows.append(Double(abs(mean(level(brow).map(\.y)) - mean(e.map(\.y)))))
            }
        }
        func average(_ v: [Double], or rest: Double) -> Double { v.isEmpty ? rest : v.reduce(0, +) / Double(v.count) }
        // A head turned away makes the mouth narrow; the floor keeps a
        // profile from reading as a mouth wide open.
        return Mien(open: Double(span(i.map(\.y)) / max(width, 0.25)), wide: Double(width),
                    brow: average(brows, or: Mien.rest.brow), eye: average(eyes, or: Mien.rest.eye),
                    roll: Double(roll))
    }
}

/// Learns what a performer's face looks like at rest, from the looks at
/// the stage: the middle value of each measure over the last while. A
/// talking face moves round its rest, so the middle is the rest.
public struct Neutral: Sendable {
    /// Looks remembered: at three a second, about half a minute.
    public var memory: Int
    /// Looks needed before the rest is believed.
    public var fewest: Int
    private var seen: [Mien] = []

    public init(memory: Int = 90, fewest: Int = 15) { self.memory = memory; self.fewest = fewest }

    public mutating func feed(_ face: Mien) {
        seen.append(face)
        if seen.count > memory { seen.removeFirst(seen.count - memory) }
    }

    public mutating func forget() { seen = [] }

    /// Nil until enough has been seen.
    public var rest: Mien? {
        guard seen.count >= fewest else { return nil }
        func middle(_ get: (Mien) -> Double) -> Double { seen.map(get).sorted()[seen.count / 2] }
        return Mien(open: middle(\.open), wide: middle(\.wide), brow: middle(\.brow), eye: middle(\.eye), roll: 0)
    }
}

/// Says when a face goes from rest into an expression, once per
/// expression. It must hold for two looks: one odd reading is noise.
public struct FaceCue: Sendable {
    public var on: Double
    public var off: Double
    /// Seconds between two cues at the least.
    public var rest: Double
    private var armed = true
    private var last = -1000.0
    private var held = 0

    public init(on: Double = 0.6, off: Double = 0.3, rest: Double = 6) {
        self.on = on; self.off = off; self.rest = rest
    }

    public mutating func feed(time: Double, lively: Double) -> Bool {
        if lively <= off { armed = true }
        held = lively >= on ? held + 1 : 0
        guard armed, held >= 2, time - last >= rest else { return false }
        armed = false
        last = time
        return true
    }
}
