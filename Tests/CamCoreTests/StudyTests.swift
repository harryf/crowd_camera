import Foundation
import Testing
@testable import CamCore

@Suite struct StudyTests {
    static func sound(_ time: Double, _ level: Double) -> RoomSound {
        RoomSound(time: time, laugh: level, cheer: 0, speech: 0.5)
    }

    @Test func aSoundRowReadsBackAndTheLabReadsItsFirstColumns() {
        let row = Study.soundRow(RoomSound(time: 12.25, laugh: 0.61, cheer: 0.1, speech: 0.3, music: 0.2),
                                 line: 0.55, held: true, moving: false, laughing: true, clock: "21:14:32")
        #expect(row == "12.25,0.61,0.1,0.3,0.2,0.55,1,0,1,21:14:32")
        let back = Study.heard(Study.soundHeader + "\n" + row)
        #expect(back.count == 1)
        #expect(back[0].sound.laugh == 0.61)
        #expect(back[0].held && back[0].laughing && !back[0].moving)
        #expect(back[0].clock == "21:14:32")
        #expect(Study.soundHeader.hasPrefix("time,laugh,cheer,speech,music,"))
    }

    @Test func aSwellUnderTheLineIsANearMissUnlessALaughIsClose() {
        var rows: [Study.Heard] = []
        for i in 0..<120 {
            let t = Double(i) * 0.25
            // A swell at 5 s that stays under the line, a real laugh at 20 s
            // with a swell just before it.
            let level = (t >= 5 && t < 6) ? 0.45 : ((t >= 18 && t < 19) ? 0.45 : ((t >= 20 && t < 22) ? 0.8 : 0.1))
            rows.append(Study.Heard(sound: Self.sound(t, level), line: 0.55, laughing: t >= 20 && t < 22, clock: "c\(i)"))
        }
        let near = Study.nearMisses(rows)
        #expect(near.count == 1)
        #expect(near.first?.time == 5)
        #expect(near.first?.peak == 0.45)
    }

    @Test func musicAndAMovingPhoneAreNotNearMisses() {
        let rows = (0..<8).map { Study.Heard(sound: Self.sound(Double($0) * 0.25, 0.5), line: 0.55, held: $0 < 4, moving: $0 >= 4) }
        #expect(Study.nearMisses(rows).isEmpty)
    }

    @Test func aPhotoIsFollowedThroughTheLog() {
        let log = [
            #"{"kind":"burst","cue":"laugh","ids":["a","b"],"kept_scores":[0.8,0.4],"shots":4}"#,
            #"{"kind":"burst","cue":"steady","ids":["c"],"kept_scores":[0.2],"shots":2}"#,
            #"{"kind":"hand","id":"h","score":0.1}"#,
            #"{"kind":"pruned","ids":["b"]}"#,
            #"{"kind":"liked","ids":["a"]}"#,
            #"{"kind":"liked","ids":["c"]}"#,
            #"{"kind":"unliked","ids":["c"]}"#,
            #"{"kind":"deleted","ids":["c"]}"#,
            #"{"kind":"shared","ids":["a","h","gone"]}"#,
            "not json",
        ].joined(separator: "\n")
        let events = Study.events(log)
        #expect(events.count == 9)
        let fates = Study.fates(events)
        #expect(fates.map(\.id) == ["a", "b", "c", "h"])
        #expect(fates[0] == Study.Fate(id: "a", score: 0.8, cue: "laugh", liked: true, shared: true))
        #expect(fates[1].pruned && !fates[1].stayed)
        #expect(fates[2].deleted && !fates[2].liked && fates[2].cue == "steady")
        #expect(fates[3].cue == "hand" && fates[3].shared && fates[3].stayed)
    }

    @Test func agreementCountsPairsInTheRightOrder() {
        #expect(Study.agreement(wanted: [0.9, 0.8], unwanted: [0.1, 0.2]) == 1)
        #expect(Study.agreement(wanted: [0.1], unwanted: [0.9]) == 0)
        #expect(Study.agreement(wanted: [0.5, 0.9], unwanted: [0.5, 0.7]) == 0.625)
        #expect(Study.agreement(wanted: [], unwanted: [0.5]) == nil)
    }

    @Test func reasonsAreCounted() {
        let events = Study.events([
            #"{"kind":"passed","why":"music"}"#, #"{"kind":"passed","why":"busy"}"#, #"{"kind":"passed","why":"music"}"#,
        ].joined(separator: "\n"))
        let tally = Study.tally(events, kind: "passed", by: "why")
        #expect(tally.map(\.name) == ["music", "busy"])
        #expect(tally.map(\.count) == [2, 1])
    }

    @Test func aLaughHeldBackByMusicIsNoticedOnce() {
        var passed = Passed(), real = LaughTrigger()
        var reasons: [String] = []
        for i in 0..<40 {
            let sound = Self.sound(Double(i) * 0.25, i >= 8 && i < 20 ? 0.9 : 0.05)
            let events = real.feed(sound, blocked: true)
            let began = events.contains { if case .started = $0 { return true } else { return false } }
            if let why = passed.feed(sound, on: real.on, reason: "music", started: began, laughing: real.isLaughing) { reasons.append(why) }
        }
        #expect(reasons == ["music"])
    }

    @Test func aLaughThatStartedIsNotPassedOver() {
        var passed = Passed(), real = LaughTrigger()
        var reasons: [String] = []
        for i in 0..<40 {
            let sound = Self.sound(Double(i) * 0.25, i >= 8 && i < 20 ? 0.9 : 0.05)
            let events = real.feed(sound)
            let began = events.contains { if case .started = $0 { return true } else { return false } }
            if let why = passed.feed(sound, on: real.on, reason: nil, started: began, laughing: real.isLaughing) { reasons.append(why) }
        }
        #expect(reasons.isEmpty)
    }
}
