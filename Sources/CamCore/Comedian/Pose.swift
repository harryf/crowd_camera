import CoreGraphics
import Foundation

/// A body as joints in the picture, and how much is going on in it. A
/// comedian at rest stands straight with one hand at the mouth (the
/// microphone); an act-out throws the arms out, bends the body or drops it.
public struct Pose: Sendable, Equatable {
    public enum Joint: String, CaseIterable, Sendable {
        case nose, leftShoulder, rightShoulder, leftElbow, rightElbow, leftWrist, rightWrist
        case leftHip, rightHip, leftKnee, rightKnee, leftAnkle, rightAnkle
    }

    /// 0 to 1 in the upright picture, origin top left.
    public var joints: [Joint: CGPoint]
    /// The picture's width over its height, so that sideways and up compare.
    public var aspect: Double

    public init(joints: [Joint: CGPoint], aspect: Double) { self.joints = joints; self.aspect = aspect }

    private func at(_ joint: Joint) -> CGPoint? {
        joints[joint].map { CGPoint(x: $0.x * aspect, y: $0.y) }
    }

    private func middle(_ a: Joint, _ b: Joint) -> CGPoint? {
        guard let p = at(a), let q = at(b) else { return at(a) ?? at(b) }
        return CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2)
    }

    /// Shoulders to hips: the body's own ruler. From the back of a room
    /// the hips are often behind somebody's head; then the shoulders'
    /// width stands in, a torso being about one and a half of it.
    var torso: Double? {
        if let top = middle(.leftShoulder, .rightShoulder), let low = middle(.leftHip, .rightHip),
           joints[.leftHip] != nil || joints[.rightHip] != nil,
           joints[.leftShoulder] != nil || joints[.rightShoulder] != nil {
            let length = hypot(top.x - low.x, top.y - low.y)
            if length > 0.01 { return length }
        }
        guard let a = at(.leftShoulder), let b = at(.rightShoulder) else { return nil }
        let across = hypot(a.x - b.x, a.y - b.y) * 1.5
        return across > 0.01 ? across : nil
    }

    static func ramp(_ x: Double, from: Double, to: Double) -> Double {
        min(1, max(0, (x - from) / (to - from)))
    }

    /// One arm: flung out to the side, or up over the head. A hand at the
    /// mouth is neither. A whole arm held out reads as about 0.7 torsos
    /// (the wrist is found short of the hand, and the arm seldom points
    /// straight sideways), so 0.85 is all the way.
    func arm(wrist: Joint, shoulder: Joint, torso: Double) -> Double {
        guard let w = at(wrist), let s = at(shoulder) else { return 0 }
        let out = Pose.ramp(abs(w.x - s.x) / torso, from: 0.35, to: 0.85)
        var up = 0.0
        if let nose = at(.nose) { up = Pose.ramp((nose.y - w.y) / torso, from: 0.1, to: 0.7) }
        return max(out, up)
    }

    /// 0 to 1: how far the body is from standing at the microphone. First
    /// guesses throughout, to be set from real sets.
    public var energy: Double {
        let parts = self.parts.values.sorted(by: >)
        guard parts.count >= 2 else { return 0 }
        return min(1, parts[0] + 0.25 * parts[1])
    }

    /// What the energy is made of, for the lab and the log.
    public var parts: [String: Double] {
        guard let torso else { return [:] }
        let left = arm(wrist: .leftWrist, shoulder: .leftShoulder, torso: torso)
        let right = arm(wrist: .rightWrist, shoulder: .rightShoulder, torso: torso)
        let arms = max(left, right) * 0.85 + min(left, right) * 0.15

        var lean = 0.0
        if let top = middle(.leftShoulder, .rightShoulder), let low = middle(.leftHip, .rightHip),
           joints[.leftHip] != nil || joints[.rightHip] != nil {
            let degrees = atan2(abs(top.x - low.x), abs(low.y - top.y)) * 180 / .pi
            lean = Pose.ramp(degrees, from: 15, to: 45)
        }

        // Standing, hips to ankles is about one and a half torsos.
        var drop = 0.0
        if let low = middle(.leftHip, .rightHip), let feet = middle(.leftAnkle, .rightAnkle) {
            drop = Pose.ramp(1.15 - (feet.y - low.y) / torso, from: 0, to: 0.5)
        }

        var stride = 0.0
        if let a = at(.leftAnkle), let b = at(.rightAnkle) {
            stride = Pose.ramp(abs(a.x - b.x) / torso, from: 0.9, to: 1.7) * 0.8
        }

        return ["arms": arms, "lean": lean, "drop": drop, "stride": stride]
    }
}

/// Says when a body goes from rest into an act-out, once per act-out.
public struct GestureCue: Sendable {
    /// Energy that sets the camera off.
    public var on: Double
    /// Energy the body must fall back to before the next one counts.
    public var off: Double
    /// Seconds between two cues at the least.
    public var rest: Double
    private var armed = true
    private var last = -1000.0

    public init(on: Double = 0.45, off: Double = 0.3, rest: Double = 4) {
        self.on = on; self.off = off; self.rest = rest
    }

    public mutating func feed(time: Double, energy: Double) -> Bool {
        if energy <= off { armed = true }
        guard armed, energy >= on, time - last >= rest else { return false }
        armed = false
        last = time
        return true
    }
}
