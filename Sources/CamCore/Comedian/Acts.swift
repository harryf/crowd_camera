import CoreGraphics
import CoreImage
import Foundation

/// What a performer looks like from the back of a room, as spreads of
/// colour over the head (hair, a cap, a bald head), the chest and the
/// thighs: two people in dark tops still differ in the other two. Enough to
/// tell tonight's acts apart and to know the host when they come back. It
/// says nothing about who somebody is and is not kept after the show.
public struct Wear: Sendable, Equatable {
    /// Per part eight colours round the wheel, then four greys from dark
    /// to light; head, chest and thighs one after the other, weighed by
    /// `shares`. Adds up to 1.
    public var bins: [Double]

    /// How much head, chest and thighs count. The thighs least: from the
    /// back of a room they are often behind somebody's head.
    public static let shares = [0.35, 0.4, 0.25]

    /// One spread out of its parts, in the order of `shares`.
    public static func join(_ parts: [Wear]) -> Wear? {
        guard parts.count == shares.count else { return nil }
        return Wear(bins: zip(parts, shares).flatMap { part, share in part.bins.map { $0 * share } })
    }

    /// The likeness of each part alone, 0 to 1, for the lab.
    public func parts(like other: Wear) -> [Double] {
        guard bins.count == 12 * Wear.shares.count, other.bins.count == bins.count else { return [] }
        return Wear.shares.indices.map { p in
            (0..<12).reduce(0) { $0 + min(bins[p * 12 + $1], other.bins[p * 12 + $1]) } / Wear.shares[p]
        }
    }

    public init(bins: [Double]) { self.bins = bins }

    /// From pixels, four bytes each: red, green, blue and one unused.
    public init?(rgba: [UInt8]) {
        var bins = [Double](repeating: 0, count: 12)
        var n = 0.0
        var i = 0
        while i + 3 < rgba.count {
            let r = Double(rgba[i]) / 255, g = Double(rgba[i + 1]) / 255, b = Double(rgba[i + 2]) / 255
            i += 4
            let top = max(r, g, b), low = min(r, g, b)
            let spread = top - low
            if top > 0.2, spread / max(top, 0.001) > 0.25 {
                var hue: Double
                if top == r { hue = (g - b) / spread } else if top == g { hue = 2 + (b - r) / spread } else { hue = 4 + (r - g) / spread }
                hue = (hue / 6).truncatingRemainder(dividingBy: 1)
                if hue < 0 { hue += 1 }
                bins[min(7, Int(hue * 8))] += 1
            } else {
                bins[8 + min(3, Int(top * 4))] += 1
            }
            n += 1
        }
        guard n > 0 else { return nil }
        self.bins = bins.map { $0 / n }
    }

    /// 0 to 1: how much two spreads overlap.
    public func like(_ other: Wear) -> Double {
        zip(bins, other.bins).reduce(0) { $0 + min($1.0, $1.1) }
    }

    public static func mean(_ wears: [Wear]) -> Wear? {
        guard let first = wears.first else { return nil }
        var sum = [Double](repeating: 0, count: first.bins.count)
        for wear in wears { for (i, b) in wear.bins.enumerated() where i < sum.count { sum[i] += b } }
        return Wear(bins: sum.map { $0 / Double(wears.count) })
    }

    /// The chest of a body box: under the face, over the belt, away from
    /// the arms. 0 to 1, origin top left.
    public static func chest(of body: CGRect) -> CGRect {
        CGRect(x: body.minX + body.width * 0.3, y: body.minY + body.height * 0.22,
               width: body.width * 0.4, height: body.height * 0.3)
    }

    /// The head: the top of the body box, its middle.
    public static func head(of body: CGRect) -> CGRect {
        CGRect(x: body.minX + body.width * 0.3, y: body.minY + body.height * 0.01,
               width: body.width * 0.4, height: body.height * 0.11)
    }

    /// The thighs: under the belt, over the knees.
    public static func thighs(of body: CGRect) -> CGRect {
        CGRect(x: body.minX + body.width * 0.3, y: body.minY + body.height * 0.56,
               width: body.width * 0.4, height: body.height * 0.16)
    }

    /// Head, chest and thighs laid on the joints, so an arm thrown out or
    /// a wide stance does not move them. Nil without shoulders and hips.
    public static func places(of pose: Pose) -> [CGRect]? {
        func mid(_ a: Pose.Joint, _ b: Pose.Joint) -> CGPoint? {
            guard let p = pose.joints[a], let q = pose.joints[b] else { return nil }
            return CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2)
        }
        guard let top = mid(.leftShoulder, .rightShoulder), let low = mid(.leftHip, .rightHip),
              let ls = pose.joints[.leftShoulder], let rs = pose.joints[.rightShoulder] else { return nil }
        let long = low.y - top.y
        guard long > 0.03 else { return nil }
        // Side on, the shoulders are one behind the other: still a width.
        let wide = max(abs(ls.x - rs.x), long * 0.35 / max(0.2, pose.aspect))
        let head: CGRect
        if let nose = pose.joints[.nose] {
            head = CGRect(x: nose.x - wide * 0.3, y: nose.y - long * 0.32, width: wide * 0.6, height: long * 0.42)
        } else {
            head = CGRect(x: top.x - wide * 0.3, y: top.y - long * 0.5, width: wide * 0.6, height: long * 0.4)
        }
        let chest = CGRect(x: (top.x + low.x) / 2 - wide * 0.3, y: top.y + long * 0.15, width: wide * 0.6, height: long * 0.6)
        var knee = low.y + long * 0.75
        if let knees = mid(.leftKnee, .rightKnee), knees.y > low.y + long * 0.3 { knee = knees.y }
        let thighs = CGRect(x: low.x - wide * 0.35, y: low.y + (knee - low.y) * 0.15, width: wide * 0.7, height: (knee - low.y) * 0.65)
        return [head, chest, thighs]
    }

    /// Reads head, chest and thighs out of an upright picture: by the
    /// joints when they were found, else by the body box.
    public static func read(_ image: CIImage, body: CGRect, pose: Pose? = nil, context: CIContext) -> Wear? {
        let places = pose.flatMap(places) ?? [head(of: body), chest(of: body), thighs(of: body)]
        return join(places.compactMap { read(image, part: $0, context: context) })
    }

    private static func read(_ image: CIImage, part chest: CGRect, context: CIContext) -> Wear? {
        let e = image.extent
        let rect = CGRect(x: e.minX + chest.minX * e.width, y: e.minY + (1 - chest.maxY) * e.height,
                          width: chest.width * e.width, height: chest.height * e.height).intersection(e)
        guard rect.width >= 4, rect.height >= 4 else { return nil }
        let side = 12
        let small = image.cropped(to: rect)
            .transformed(by: CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
            .transformed(by: CGAffineTransform(scaleX: CGFloat(side) / rect.width, y: CGFloat(side) / rect.height))
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        context.render(small, toBitmap: &pixels, rowBytes: side * 4, bounds: CGRect(x: 0, y: 0, width: side, height: side),
                       format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return Wear(rgba: pixels)
    }
}

/// Follows who is on stage through a show, without names: the first person
/// seen is 1, the next new one 2, and somebody who comes back (the host)
/// gets their old number. People are told apart by what they wear.
public struct Acts: Sendable {
    /// Looks at the stage that are weighed together, about two seconds.
    public var window: Int
    /// Likeness from which a person is the one already known.
    public var same: Double
    /// Likeness under which the person on stage is no longer the current one.
    public var other: Double
    /// Seconds without anybody before the stage counts as empty.
    public var gap: Double
    /// Seconds the clothing must stay unlike the current person before
    /// somebody else is believed. Arms across the chest and a turn to the
    /// side pass in less.
    public var patience: Double

    public private(set) var known: [Wear] = []
    /// Who is on stage, from 1. Nil while the stage is empty or the person
    /// has not been looked at long enough.
    public private(set) var current: Int?
    private var recent: [Wear] = []
    private var emptySince: Double?
    private var unlikeSince: Double?
    private var rebasing = false

    /// Likeness under which one look alone is not the current person: for
    /// the cues, which cannot wait two seconds. Laxer than `other`, since
    /// one look in a gesture reads lower than the mean of six.
    public var glance: Double
    /// Seconds of empty stage after which whoever appears has to prove
    /// they are the same person: a hand-over often looks like this. A
    /// comedian who steps off and comes back passes the proof.
    public var pause = 1.5
    /// Somebody has appeared after an empty moment and is not yet judged.
    public private(set) var fresh = false

    /// Set on the sixth home test (two people in dark tops, 8 frames):
    /// the same person 0.81 to 0.97, also with an arm thrown out; the two
    /// against each other 0.67 to 0.75.
    public init(window: Int = 6, same: Double = 0.82, other: Double = 0.78, gap: Double = 6, patience: Double = 3,
                glance: Double = 0.6) {
        self.window = window; self.same = same; self.other = other; self.gap = gap; self.patience = patience
        self.glance = glance
    }

    public var count: Int { known.count }

    /// The clothes on stage have stopped matching the current person and
    /// it is not yet settled whether that is somebody new.
    public var inDoubt: Bool { unlikeSince != nil }

    /// How well one look matches the current person, without the two
    /// seconds of weighing: for telling at once that the body in the
    /// picture is not the act's (a hand-over, somebody walking in). Nil
    /// while nobody is known; 1 while the clothes are being learned again
    /// after a zoom.
    public func looksLike(_ wear: Wear) -> Double? {
        guard let current else { return nil }
        return rebasing ? 1 : wear.like(known[current - 1])
    }

    /// Likeness of the last looks to the current person, for the log.
    public private(set) var likeness = 0.0

    /// The zoom has moved: the same clothes read differently from nearer
    /// or farther, and a zoom does not change who is on stage. The next
    /// looks are taken as the current person's clothes, not compared.
    public mutating func rebase() {
        recent = []
        // Not for somebody who has just appeared after an empty stage:
        // a newcomer's clothes must not be written over the last person's.
        rebasing = current != nil && !fresh
    }

    /// One look at the stage. `wear` is nil when nobody stands there.
    @discardableResult
    public mutating func feed(time: Double, wear: Wear?) -> Int? {
        guard let wear else {
            if emptySince == nil { emptySince = time }
            if time - (emptySince ?? time) >= gap {
                current = nil
                recent = []
                unlikeSince = nil
                rebasing = false
                fresh = false
            }
            return current
        }
        if let since = emptySince, current != nil, time - since >= pause {
            // Looks from before the gap say nothing about who this is.
            fresh = true
            recent = []
            rebasing = false
        }
        emptySince = nil
        recent.append(wear)
        if recent.count > window { recent.removeFirst(recent.count - window) }
        guard recent.count >= window, let now = Wear.mean(recent) else { return current }
        if rebasing, let current {
            rebasing = false
            unlikeSince = nil
            known[current - 1] = now
            likeness = 1
            return current
        }
        if let current {
            likeness = now.like(known[current - 1])
            // The mean of the last looks still carries a disturbance for
            // two seconds after it is over; a look that is plainly the
            // current person ends the doubt at once.
            if fresh {
                // After an empty stage there is no benefit of the doubt:
                // plainly the same person, or somebody else at once.
                fresh = false
                if likeness >= same {
                    unlikeSince = nil
                    return current
                }
                unlikeSince = time - patience
            }
            if likeness >= other || wear.like(known[current - 1]) >= same {
                unlikeSince = nil
                // What they wear is learned a little better with every sure look.
                if likeness >= same, let both = Wear.mean([Wear](repeating: known[current - 1], count: 19) + [now]) {
                    known[current - 1] = both
                }
                return current
            }
            if unlikeSince == nil { unlikeSince = time }
            if time - (unlikeSince ?? time) < patience { return current }
        }
        unlikeSince = nil
        // Somebody else, or the first look after an empty stage.
        var best: (index: Int, like: Double)?
        for (i, wear) in known.enumerated() where i + 1 != current {
            let like = now.like(wear)
            if like >= same, like > (best?.like ?? 0) { best = (i, like) }
        }
        if let best {
            current = best.index + 1
            likeness = best.like
        } else {
            known.append(now)
            current = known.count
            likeness = 1
        }
        return current
    }
}
