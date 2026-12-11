import Foundation
import Testing
@testable import CrowdCore

private func feed(_ trigger: inout LaughTrigger, _ levels: [Double], step: Double = 0.25, from: Double = 0) -> [LaughTrigger.Event] {
    var events: [LaughTrigger.Event] = []
    for (i, level) in levels.enumerated() {
        events += trigger.feed(RoomSound(time: from + Double(i) * step, laugh: level, cheer: 0, speech: 0))
    }
    return events
}

@Suite struct RoomSoundTests {
    @Test func takesTheStrongestLaughClass() {
        let sound = RoomSound(time: 1, confidences: ["laughter": 0.4, "belly_laugh": 0.9, "speech": 0.2, "applause": 0.1])
        #expect(sound.laugh == 0.9)
        #expect(sound.cheer == 0.1)
        #expect(sound.speech == 0.2)
    }

    @Test func applauseCountsForLessThanLaughter() {
        let clap = RoomSound(time: 0, laugh: 0, cheer: 1, speech: 0)
        let laugh = RoomSound(time: 0, laugh: 1, cheer: 0, speech: 0)
        #expect(clap.reaction < laugh.reaction)
        #expect(clap.reaction > 0.5)
    }

    @Test func speechAloneIsNoReaction() {
        #expect(RoomSound(time: 0, confidences: ["speech": 0.99]).reaction == 0)
    }
}

@Suite struct LaughTriggerTests {
    @Test func oneLoudReadingIsNotALaugh() {
        var trigger = LaughTrigger()
        #expect(feed(&trigger, [0, 0.9, 0, 0, 0]).isEmpty)
    }

    @Test func twoLoudReadingsStartALaughAndQuietEndsIt() {
        var trigger = LaughTrigger()
        let events = feed(&trigger, [0, 0.9, 0.9, 0.9, 0, 0, 0, 0, 0])
        #expect(events == [.started(0.5), .ended(1.75)])
    }

    @Test func aLongRoarIsCutAtTheLongestLength() {
        var trigger = LaughTrigger(longest: 2)
        let events = feed(&trigger, Array(repeating: 0.9, count: 12))
        #expect(events.first == .started(0.25))
        #expect(events.contains(.ended(2.25)))
    }

    @Test func noSecondLaughInsideTheRest() {
        var trigger = LaughTrigger(rest: 4)
        let events = feed(&trigger, [0.9, 0.9, 0, 0, 0, 0, 0, 0.9, 0.9, 0.9, 0, 0, 0, 0, 0])
        #expect(events.filter { if case .started = $0 { return true } else { return false } }.count == 1)
    }

    @Test func aSecondLaughAfterTheRest() {
        var trigger = LaughTrigger(rest: 1)
        let events = feed(&trigger, [0.9, 0.9, 0, 0, 0, 0, 0, 0, 0, 0, 0.9, 0.9, 0.9])
        #expect(events.filter { if case .started = $0 { return true } else { return false } }.count == 2)
    }

    @Test func highSensitivityHearsWhatLowDoesNot() {
        var low = LaughTrigger(on: Sensitivity.low.on), high = LaughTrigger(on: Sensitivity.high.on)
        let levels = [0.5, 0.5, 0.5, 0.5]
        #expect(feed(&low, levels).isEmpty)
        #expect(!feed(&high, levels).isEmpty)
    }

    /// Real readings: Harry's set of 28 Nov 2026, 12:40 to 14:30. His own
    /// notes put the heckle laughs between 13:15 and 14:22 and nothing during
    /// the ringtone setup, 12:53 to 13:08.
    @Test func findsTheHeckleLaughsInTheRealRecording() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("heckle-1128.csv")
        let rows = try String(contentsOf: url, encoding: .utf8).split(separator: "\n").dropFirst().map { line -> RoomSound in
            let f = line.split(separator: ",").map { Double($0)! }
            return RoomSound(time: f[0], laugh: f[1], cheer: f[2], speech: f[3])
        }
        var trigger = LaughTrigger()
        var starts: [Double] = []
        for row in rows {
            for case .started(let t) in trigger.feed(row) { starts.append(t) }
        }
        let inHeckle = starts.filter { $0 >= 795 && $0 <= 862 }
        let inSetup = starts.filter { $0 >= 773 && $0 <= 788 }
        #expect(inHeckle.count >= 5)
        #expect(inSetup.isEmpty)
    }
}

@Suite struct BurstPickerTests {
    @Test func keepsTheBestInOrder() {
        #expect(BurstPicker(keep: 2, floor: 0.1).pick([0.2, 0.5, 0.05, 0.4]) == [1, 3])
    }

    @Test func dropsEverythingUnderTheFloor() {
        #expect(BurstPicker(keep: 2, floor: 0.3).pick([0.1, 0.2]).isEmpty)
    }

    @Test func earlierShotWinsATie() {
        #expect(BurstPicker(keep: 1, floor: 0).pick([0.4, 0.4]) == [0])
    }

    @Test func keepAllWhenAsked() {
        #expect(BurstPicker(keep: 9, floor: 0).pick([0.1, 0.3, 0.2]) == [1, 2, 0])
    }
}

@Suite struct FaceMathTests {
    @Test func aClosedMouthIsNoLaugh() {
        let face = ScoredFace(size: 0.2, mouthOpen: 0.02, smile: 0.25, quality: 0.5, box: .zero)
        #expect(face.laugh == 0)
        #expect(face.worth == 0)
    }

    @Test func anOpenGrinIsALaugh() {
        let face = ScoredFace(size: 0.2, mouthOpen: 0.45, smile: 0.4, quality: 0.5, box: .zero)
        #expect(face.laugh >= 0.5)
    }

    @Test func aBigFaceIsWorthMoreThanASmallOne() {
        let big = ScoredFace(size: 0.25, mouthOpen: 0.4, smile: 0.4, quality: 0.4, box: .zero)
        let small = ScoredFace(size: 0.04, mouthOpen: 0.4, smile: 0.4, quality: 0.4, box: .zero)
        #expect(big.worth > small.worth)
    }

    @Test func aPhotoWithNoFacesScoresZero() {
        #expect(ScoredShot(faces: []).score == 0)
    }
}

private func realRows(scale: Double = 1) throws -> [RoomSound] {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("heckle-1128.csv")
    return try String(contentsOf: url, encoding: .utf8).split(separator: "\n").dropFirst().map { line in
        let f = line.split(separator: ",").map { Double($0)! }
        return RoomSound(time: f[0], laugh: f[1] * scale, cheer: f[2] * scale, speech: f[3])
    }
}

@Suite struct AutoLevelTests {
    @Test func holdsTheStartLineWhileWarmingUp() {
        var level = AutoLevel(warmUp: 120)
        for i in 0..<200 { _ = level.feed(RoomSound(time: Double(i) * 0.25, laugh: 0.9, cheer: 0, speech: 0)) }
        #expect(level.isWarmingUp)
        #expect(level.line == Sensitivity.auto.on)
    }

    @Test func aQuietRoomLowersTheLineButNotUnderTheFloor() {
        var level = AutoLevel(warmUp: 10)
        for i in 0..<2400 { _ = level.feed(RoomSound(time: Double(i) * 0.25, laugh: i % 20 == 0 ? 0.4 : 0.02, cheer: 0, speech: 0)) }
        #expect(level.line < Sensitivity.auto.on)
        #expect(level.line >= level.floor)
    }

    @Test func aRoaringRoomRaisesTheLineButNotOverTheCeiling() {
        var level = AutoLevel(warmUp: 10)
        for i in 0..<2400 { _ = level.feed(RoomSound(time: Double(i) * 0.25, laugh: i % 3 == 0 ? 0.97 : 0.2, cheer: 0, speech: 0)) }
        #expect(level.line > Sensitivity.auto.on)
        #expect(level.line <= level.ceiling)
    }

    /// The real heckle stretch played 40% quieter: the fixed line misses
    /// most of it, the learned line still finds laughs.
    @Test func aColdRoomStillGivesLaughs() throws {
        var level = AutoLevel(warmUp: 20), auto = LaughTrigger(), fixed = LaughTrigger()
        var autoCount = 0, fixedCount = 0
        for row in try realRows(scale: 0.6) {
            auto.on = level.feed(row)
            for case .started in auto.feed(row) { autoCount += 1 }
            for case .started in fixed.feed(row) { fixedCount += 1 }
        }
        #expect(autoCount > fixedCount)
        #expect(autoCount >= 4)
    }
}

@Suite struct FramingTests {
    @Test func staysWideWhenFacesReachTheEdges() {
        let faces = [CGRect(x: 0.02, y: 0.3, width: 0.1, height: 0.1), CGRect(x: 0.85, y: 0.4, width: 0.1, height: 0.1)]
        #expect(Framing.zoom(for: faces) == 1)
    }

    @Test func zoomsInOnACrowdInTheMiddle() {
        let faces = [CGRect(x: 0.35, y: 0.4, width: 0.1, height: 0.1), CGRect(x: 0.55, y: 0.45, width: 0.1, height: 0.1)]
        let zoom = Framing.zoom(for: faces)
        #expect(zoom > 1.5)
        #expect(zoom <= 2.5)
    }

    @Test func oneFaceIsNotACrowd() {
        #expect(Framing.zoom(for: [CGRect(x: 0.45, y: 0.45, width: 0.1, height: 0.1)]) == 1)
    }
}

@Suite struct BudgetTests {
    private func photo(_ id: String, _ score: Double, laugh: Int = 1) -> PhotoRecord {
        PhotoRecord(id: id, laugh: laugh, taken: Date(timeIntervalSince1970: 0), score: score, laughing: 1, faces: [])
    }

    @Test func nothingToRemoveUnderTheLimit() {
        #expect(Budget.over([photo("a", 0.2), photo("b", 0.3)], limit: 2).isEmpty)
    }

    @Test func removesTheWeakestFirst() {
        #expect(Budget.over([photo("a", 0.5), photo("b", 0.1), photo("c", 0.3)], limit: 1) == ["b", "c"])
    }

    @Test func neverRemovesAPhotoTakenByHand() {
        #expect(Budget.over([photo("hand", 0, laugh: 0), photo("b", 0.4), photo("c", 0.6)], limit: 2) == ["b"])
    }
}

@Suite struct LookTests {
    private let small = FaceBox(x: 0.45, y: 0.4, w: 0.08, h: 0.08, worth: 0.3)

    @Test func noCropWithoutFaces() {
        #expect(LookEngine.cropRect(faces: []) == nil)
    }

    @Test func noCropWhenTheFaceIsAlreadyBig() {
        #expect(LookEngine.cropRect(faces: [FaceBox(x: 0.3, y: 0.3, w: 0.2, h: 0.2, worth: 0.4)]) == nil)
    }

    @Test func cropsInOnASmallFaceAndStaysInsideThePhoto() throws {
        let cut = try #require(LookEngine.cropRect(faces: [FaceBox(x: 0.9, y: 0.02, w: 0.08, h: 0.08, worth: 0.3)]))
        #expect(cut.width < 0.9)
        #expect(cut.minX >= 0 && cut.maxX <= 1.0001 && cut.minY >= 0 && cut.maxY <= 1.0001)
        #expect(cut.contains(CGPoint(x: 0.94, y: 0.06)))
    }

    @Test func theFaceSitsAboveTheMiddleOfTheCrop() throws {
        let cut = try #require(LookEngine.cropRect(faces: [small]))
        #expect(small.rect.midY < cut.midY)
    }

    @Test func aPhotoKeepsItsOwnLookOverTheShows() {
        var show = ShowRecord(id: "s", started: Date())
        show.look = Look(preset: .club)
        var photo = PhotoRecord(id: "p", laugh: 1, taken: Date(), score: 0.3, laughing: 1, faces: [])
        #expect(show.look(for: photo).preset == .club)
        photo.look = Look(preset: .mono)
        #expect(show.look(for: photo).preset == .mono)
    }

    @Test func keywordsNameTheVenueAndTheLaugh() {
        var show = ShowRecord(id: "s", started: Date())
        show.place = "ROBIN's"
        let photo = PhotoRecord(id: "p", laugh: 4, taken: Date(), score: 0.5, laughing: 3, faces: [])
        let words = LookEngine.keywords(photo: photo, show: show)
        #expect(words.contains("ROBIN's") && words.contains("laughing") && words.contains("big laugh"))
        #expect(show.albumTitle.hasSuffix("ROBIN's"))
    }
}
