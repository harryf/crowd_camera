import CoreGraphics
import CoreImage
import Foundation

/// What a performer wears, as a spread of colours over the chest. Enough to
/// tell tonight's acts apart and to know the host when they come back. It
/// says nothing about who somebody is and is not kept after the show.
public struct Wear: Sendable, Equatable {
    /// Eight colours round the wheel, then four greys from dark to light.
    /// Adds up to 1.
    public var bins: [Double]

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

    /// Reads the chest of `body` out of an upright picture.
    public static func read(_ image: CIImage, body: CGRect, context: CIContext) -> Wear? {
        let e = image.extent
        let chest = chest(of: body)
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

    public init(window: Int = 6, same: Double = 0.7, other: Double = 0.5, gap: Double = 6, patience: Double = 3) {
        self.window = window; self.same = same; self.other = other; self.gap = gap; self.patience = patience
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
        rebasing = current != nil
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
            }
            return current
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
            if likeness >= other {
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
