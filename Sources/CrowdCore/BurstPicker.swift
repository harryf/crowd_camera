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
}
