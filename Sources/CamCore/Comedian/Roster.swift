import Foundation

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
