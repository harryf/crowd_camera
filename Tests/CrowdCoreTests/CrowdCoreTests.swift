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
        var low = LaughTrigger(sensitivity: .low), high = LaughTrigger(sensitivity: .high)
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
