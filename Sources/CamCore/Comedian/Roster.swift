import Foundation

/// Gives performers their numbers. A person gets one with their first
/// kept photo, not when first seen: whoever sets up the phone or walks
/// across the stage leaves no gap in the numbers.
public struct Billing: Sendable {
    /// Added to every number when a show is carried on.
    public var before: Int
    private var given: [Int: Int] = [:]

    public init(before: Int = 0) { self.before = before }

    public var count: Int { given.count }

    /// The number of an act that has one.
    public func number(of act: Int?) -> Int? { act.flatMap { given[$0] } }

    /// The number of an act, given now if it had none.
    public mutating func bill(_ act: Int?) -> Int? {
        guard let act else { return nil }
        if let number = given[act] { return number }
        let number = before + given.count + 1
        given[act] = number
        return number
    }
}

/// Keeps a comedian show small: of every performer the best few close
/// pictures and the best few wide ones, from different moments.
public enum Roster {
    /// The name a performer's photos carry until the lineup is known.
    public static func label(_ who: Int?) -> String {
        guard let who else { return "stage" }
        return "comedian-" + (who < 10 ? "0\(who)" : "\(who)")
    }

    /// A photo's file name: who, when, which cut.
    public static func name(who: Int?, stamp: String, cut: Cut?) -> String {
        ([label(who), stamp] + (cut.map { [$0.rawValue] } ?? [])).joined(separator: "_")
    }

    /// Ids to delete. Per performer and cut the best `each` stay; of two
    /// photos less than `near` seconds apart only the better one, so six
    /// keepers are six moments. Past `limit` in all, the weakest go.
    /// A photo taken by hand always stays.
    public static func over(_ photos: [PhotoRecord], each: Int, limit: Int, near: Double = 12) -> [String] {
        var stay: [PhotoRecord] = []
        var gone: [String] = []
        let ranked = photos.filter { !$0.byHand }.sorted { $0.score == $1.score ? $0.taken < $1.taken : $0.score > $1.score }
        var counts: [String: Int] = [:]
        for photo in ranked {
            let group = "\(photo.who ?? 0)/\(photo.cut?.rawValue ?? "")"
            let crowded = stay.contains {
                $0.who == photo.who && $0.cut == photo.cut && abs($0.taken.timeIntervalSince(photo.taken)) < near
            }
            if crowded || counts[group, default: 0] >= each {
                gone.append(photo.id)
            } else {
                stay.append(photo)
                counts[group, default: 0] += 1
            }
        }
        let hand = photos.count - ranked.count
        let extra = stay.count + hand - limit
        if extra > 0 { gone += stay.suffix(extra).map(\.id) }
        return gone
    }
}
