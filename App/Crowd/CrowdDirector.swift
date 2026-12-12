import Foundation

/// Crowd mode: the camera faces the audience. Zooms to fit the faces it
/// finds, scores laughing faces, prefers two or more laughing together, and
/// tells people apart by seat so one table does not fill the show.
@MainActor
final class CrowdDirector: Director {
    let mode = Mode.crowd
    private var seats = Seats()

    var people: Int { seats.count }

    func reset(after photos: [PhotoRecord]) {
        seats = Seats(first: Seats.next(after: photos))
    }

    func frame(with camera: Camera) async -> (zoom: Double, faces: Int) {
        let faces = await camera.watchFaces(seconds: 12)
        return ((Framing.zoom(for: faces) * 10).rounded() / 10, faces.count)
    }

    func judge(_ photo: Data) async -> ScoredShot {
        await Self.score([photo]).first ?? ScoredShot(faces: [])
    }

    func choose(from photos: [Data], zoom: Double, have: [PhotoRecord], keep: Int) async -> Verdict {
        let shots = await Self.score(photos)
        // Who is who, by seat.
        let places = shots.map { seats.place($0.faces.map(\.box), zoom: zoom) }
        let picks = BurstPicker(keep: keep).pick(shots, seats: places, counts: Variety.counts(have))
        return Verdict(shots: shots, picks: picks)
    }

    /// Scores photos off the main thread.
    private static func score(_ photos: [Data]) async -> [ScoredShot] {
        await Task.detached(priority: .utility) {
            photos.map { data -> ScoredShot in
                guard let image = Shot.small(data, side: 1800) else { return ScoredShot(faces: []) }
                return (try? FaceScorer.score(image)) ?? ScoredShot(faces: [])
            }
        }.value
    }
}
