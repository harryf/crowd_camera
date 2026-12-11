import CoreGraphics
import Foundation
import Testing
@testable import CrowdCore

private func sound(_ t: Double, laugh: Double = 0, cheer: Double = 0, speech: Double = 0, music: Double = 0) -> RoomSound {
    RoomSound(time: t, laugh: laugh, cheer: cheer, speech: speech, music: music)
}

private func face(_ x: Double, _ y: Double, size: Double = 0.1, open: Double = 0.45, smile: Double = 0.45, quality: Double = 1) -> ScoredFace {
    ScoredFace(size: size, mouthOpen: open, smile: smile, quality: quality,
               box: CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size))
}

private let straight = ScoredFace(size: 0.1, mouthOpen: 0, smile: 0.2, quality: 1, box: CGRect(x: 0.8, y: 0.8, width: 0.1, height: 0.1))

@Suite struct MusicGateTests {
    @Test func musicWithNobodyTalkingHoldsLaughsBack() {
        var gate = MusicGate()
        var held = false
        for i in 0..<120 { held = gate.feed(sound(Double(i) * 0.25, speech: 0.05, music: 0.85)) }
        #expect(held)
    }

    /// A comedian on a microphone reads as "music" at 0.3 to 0.6 all night.
    @Test func aTalkingComedianIsNotMusic() {
        var gate = MusicGate()
        var held = false
        for i in 0..<400 { held = gate.feed(sound(Double(i) * 0.25, speech: 0.55, music: 0.6)) || held }
        #expect(!held)
    }

    /// Seen in a silent staring bit: music reads high for a few seconds.
    @Test func aShortSilenceIsNotMusic() {
        var gate = MusicGate()
        for i in 0..<200 { _ = gate.feed(sound(Double(i) * 0.25, speech: 0.6, music: 0.4)) }
        var held = false
        for i in 200..<216 { held = gate.feed(sound(Double(i) * 0.25, speech: 0.15, music: 0.75)) || held }
        #expect(!held)
    }

    @Test func staysShutAfterTheMusicUntilSomebodyTalks() {
        var gate = MusicGate()
        var t = 0.0
        func run(_ seconds: Double, speech: Double, music: Double, cheer: Double = 0) -> Bool {
            var held = false
            for _ in 0..<Int(seconds * 4) { held = gate.feed(sound(t, cheer: cheer, speech: speech, music: music)); t += 0.25 }
            return held
        }
        let duringMusic = run(40, speech: 0.05, music: 0.85)
        // Walk-on applause: the music reading drops, nobody talks yet.
        let duringApplause = run(4, speech: 0.2, music: 0.35, cheer: 0.8)
        // The host talks: open again within a few seconds.
        let duringTalk = run(12, speech: 0.7, music: 0.35)
        #expect(duringMusic && duringApplause && !duringTalk)
    }

    @Test func givesUpWaitingForTalk() {
        var gate = MusicGate(longestHold: 20)
        var t = 0.0
        for _ in 0..<160 { _ = gate.feed(sound(t, speech: 0.05, music: 0.85)); t += 0.25 }
        var held = true
        for _ in 0..<140 { held = gate.feed(sound(t, speech: 0.2, music: 0.2)); t += 0.25 }
        #expect(!held)
    }

    @Test func aBlockedTriggerStartsNothingButFinishesItsLaugh() {
        var trigger = LaughTrigger(on: 0.5, confirm: 2, hold: 1, longest: 6, rest: 4)
        var events: [[LaughTrigger.Event]] = []
        events.append(trigger.feed(sound(0, laugh: 0.9), blocked: true))
        events.append(trigger.feed(sound(0.25, laugh: 0.9), blocked: true))
        events.append(trigger.feed(sound(0.5, laugh: 0.9)))
        events.append(trigger.feed(sound(0.75, laugh: 0.9)))
        events.append(trigger.feed(sound(1.0, laugh: 0.9), blocked: true))
        #expect(events == [[], [], [], [.started(0.75)], []])
        #expect(trigger.isLaughing)
    }

    /// Real readings: the first 100 s of a Comedy Brew set, 11 June 2026.
    /// Walk-on music to 0:45, then the host. Without the gate a laugh is
    /// heard at 0:03, over the music.
    @Test func realWalkOnMusicIsHeldBackAndTheSetIsNot() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("walkon-0611.csv")
        let rows = try String(contentsOf: url, encoding: .utf8).split(separator: "\n").dropFirst().map { line -> RoomSound in
            let f = line.split(separator: ",").map { Double($0)! }
            return RoomSound(time: f[0], laugh: f[1], cheer: f[2], speech: f[3], music: f[4])
        }
        var gate = MusicGate(), open = LaughTrigger(), gated = LaughTrigger()
        var plain: [Double] = [], kept: [Double] = [], musicUntil = 0.0
        for row in rows {
            let held = gate.feed(row)
            if held { musicUntil = row.time }
            for case .started(let t) in open.feed(row) { plain.append(t) }
            for case .started(let t) in gated.feed(row, blocked: held) { kept.append(t) }
        }
        #expect(plain.contains { $0 < 10 })
        #expect(!kept.contains { $0 < 45 })
        #expect(kept.filter { $0 > 55 } == plain.filter { $0 > 55 })
        #expect(kept.count >= 2)
        #expect(musicUntil > 40 && musicUntil < 60)
    }
}

@Suite struct GroupScoreTests {
    @Test func twoLaughingTogetherBeatOneAlone() {
        let one = ScoredShot(faces: [face(0.3, 0.4), straight, straight, straight])
        let two = ScoredShot(faces: [face(0.3, 0.4), face(0.5, 0.4), straight, straight])
        let three = ScoredShot(faces: [face(0.3, 0.4), face(0.5, 0.4), face(0.7, 0.4), straight])
        #expect(two.score > one.score * 1.8)
        #expect(three.score > two.score * 1.3)
    }

    @Test func aRoomBehindTheFacesCounts() {
        let alone = ScoredShot(faces: [face(0.3, 0.4), face(0.5, 0.4)])
        let room = ScoredShot(faces: [face(0.3, 0.4), face(0.5, 0.4), straight, straight])
        #expect(room.score > alone.score)
    }

    @Test func aGrinCountsAsLaughingAlongButATinyFaceDoesNot() {
        let grin = face(0.3, 0.4, open: 0.12, smile: 0.4)
        #expect(grin.laugh >= 0.3 && grin.laugh < 0.5)
        #expect(ScoredShot(faces: [grin]).laughing == 1)
        #expect(ScoredShot(faces: [face(0.3, 0.4, size: 0.03)]).laughing == 0)
    }

    @Test func aFadedFaceGivesWayToAFreshOne() {
        let shot = ScoredShot(faces: [face(0.3, 0.4, size: 0.2), face(0.6, 0.4, size: 0.12)])
        #expect(shot.stars(fresh: nil).first == 0)
        #expect(shot.stars(fresh: [0.4, 1]).first == 1)
        #expect(shot.score(fresh: [0.4, 1]) < shot.score)
    }
}

@Suite struct SeatsTests {
    private func box(_ x: Double, _ y: Double, _ size: Double = 0.1) -> CGRect {
        CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size)
    }

    @Test func theSameSpotIsTheSamePerson() {
        var seats = Seats()
        let first = seats.place([box(0.3, 0.4), box(0.6, 0.4)], zoom: 1)
        // Both lean a little; the order Vision reports them in flips.
        let second = seats.place([box(0.62, 0.43), box(0.27, 0.38)], zoom: 1)
        #expect(first == [0, 1])
        #expect(second == [1, 0])
        #expect(seats.count == 2)
    }

    @Test func aNeighbourIsSomebodyElse() {
        var seats = Seats()
        _ = seats.place([box(0.3, 0.4)], zoom: 1)
        #expect(seats.place([box(0.52, 0.4)], zoom: 1) == [1])
    }

    @Test func aFaceBehindIsSomebodyElse() {
        var seats = Seats()
        _ = seats.place([box(0.3, 0.4, 0.16)], zoom: 1)
        #expect(seats.place([box(0.31, 0.37, 0.06)], zoom: 1) == [1])
    }

    @Test func seatsSurviveAChangeOfZoom() {
        var seats = Seats()
        let wide = seats.place([box(0.4, 0.45, 0.06), box(0.7, 0.5, 0.06)], zoom: 1)
        // Twice the zoom: twice as far from the middle, twice the size.
        let tight = seats.place([box(0.3, 0.4, 0.12), box(0.9, 0.5, 0.12)], zoom: 2)
        #expect(wide == tight)
    }

    @Test func twoFacesNeverShareASeat() {
        var seats = Seats()
        _ = seats.place([box(0.3, 0.4)], zoom: 1)
        let both = seats.place([box(0.31, 0.4), box(0.33, 0.42)], zoom: 1)
        #expect(Set(both).count == 2)
    }
}

@Suite struct VarietyTests {
    private func photo(_ id: String, _ score: Double, stars: [Int]?, laugh: Int = 1, at: Double = 0) -> PhotoRecord {
        PhotoRecord(id: id, laugh: laugh, taken: Date(timeIntervalSince1970: at), score: score, laughing: 1, faces: [], stars: stars)
    }

    @Test func freshFadesAndStopsAtTheFloor() {
        #expect(Variety.fresh(1, counts: [:]) == 1)
        #expect(Variety.fresh(1, counts: [1: 2]) < Variety.fresh(1, counts: [1: 1]))
        #expect(Variety.fresh(1, counts: [1: 50]) == Variety.least)
    }

    @Test func weedingTakesTheThirdPhotoOfOneTableBeforeTheOnlyPhotoOfAnother() {
        let photos = [photo("a1", 0.9, stars: [1]), photo("a2", 0.8, stars: [1]), photo("a3", 0.7, stars: [1]),
                      photo("b1", 0.5, stars: [2])]
        #expect(Budget.over(photos, limit: 3) == ["a3"])
        #expect(Budget.over(photos, limit: 2) == ["a3", "b1"])
    }

    @Test func oldShowsWithoutSeatsAreWeededByScore() {
        let photos = [photo("a", 0.5, stars: nil), photo("b", 0.1, stars: nil), photo("c", 0.3, stars: nil)]
        #expect(Budget.over(photos, limit: 1) == ["b", "c"])
    }

    @Test func theSecondPhotoOfALaughGoesToOtherFaces() {
        // Seat 0 laughs hardest in both frames; seat 1 laughs in the second.
        let a = ScoredShot(faces: [face(0.3, 0.4, size: 0.2), straight, straight, straight])
        let b = ScoredShot(faces: [face(0.3, 0.4, size: 0.2, open: 0.4), face(0.6, 0.4, size: 0.18), straight, straight])
        let seats = [[0, 1, 2, 3], [0, 1, 2, 3]]
        let picks = BurstPicker(keep: 2, floor: 0).pick([a, b], seats: seats, counts: [0: 6])
        #expect(picks.first?.index == 1)
        #expect(picks.first?.stars.first == 1)
    }

    @Test func aBurstUnderTheFloorKeepsNothing() {
        let dull = ScoredShot(faces: [straight, straight])
        #expect(BurstPicker(keep: 2).pick([dull, dull], seats: [[0, 1], [0, 1]], counts: [:]).isEmpty)
    }

    @Test func oldShowFilesStillOpen() throws {
        let old = #"{"id":"p","laugh":1,"taken":0,"score":0.4,"laughing":1,"faces":[]}"#
        let photo = try JSONDecoder().decode(PhotoRecord.self, from: Data(old.utf8))
        #expect(photo.stars == nil)
    }
}
