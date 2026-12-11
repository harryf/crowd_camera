import Foundation

/// Chooses which photos of one laugh are worth keeping.
public struct BurstPicker: Sendable {
    /// Most photos kept from one laugh.
    public var keep: Int
    /// A photo under this score is dropped even if it is the best of its laugh.
    public var floor: Double

    public init(keep: Int = 2, floor: Double = 0.12) {
        self.keep = keep
        self.floor = floor
    }

    /// Indexes of the photos to keep, best first.
    public func pick(_ scores: [Double]) -> [Int] {
        scores.enumerated()
            .filter { $0.element >= floor }
            .sorted { $0.element == $1.element ? $0.offset < $1.offset : $0.element > $1.element }
            .prefix(max(0, keep))
            .map(\.offset)
    }

    public struct Pick: Sendable, Equatable {
        /// Which photo of the burst.
        public var index: Int
        /// Seats of the faces the photo is about.
        public var stars: [Int]
        /// Worth of each face, faded for people already seen a lot.
        public var worths: [Double]
    }

    /// Picks with the people in mind. `seats` gives a seat number per face
    /// per photo, `counts` how many kept photos each seat already leads.
    /// After each pick its stars count once more, so a second photo of the
    /// same laugh goes to other faces when there are any.
    public func pick(_ shots: [ScoredShot], seats: [[Int]], counts: [Int: Int]) -> [Pick] {
        var counts = counts
        var left = Array(shots.indices)
        var picks: [Pick] = []
        while picks.count < keep, !left.isEmpty {
            func fresh(_ i: Int) -> [Double] { seats[i].map { Variety.fresh($0, counts: counts) } }
            let scored = left.map { (index: $0, score: shots[$0].score(fresh: fresh($0))) }
            guard let best = scored.max(by: { $0.score == $1.score ? $0.index > $1.index : $0.score < $1.score }),
                  best.score >= floor else { break }
            let f = fresh(best.index)
            let stars = shots[best.index].stars(fresh: f).map { seats[best.index][$0] }
            picks.append(Pick(index: best.index, stars: stars, worths: shots[best.index].worths(fresh: f)))
            for seat in stars { counts[seat, default: 0] += 1 }
            left.removeAll { $0 == best.index }
        }
        return picks
    }
}
