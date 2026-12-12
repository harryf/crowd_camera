import Foundation
import Testing
@testable import CamCore

@Suite struct ModeTests {
    @Test func onlyBuiltModesRun() {
        #expect(Mode.built == [.crowd, .comedian])
        #expect(Mode.ready(.comedian) == .comedian)
        #expect(Mode.crowd.key("zoom") == "zoom")
        #expect(Mode.comedian.key("zoom") == "zoom_comedian")
        #expect(Mode.ready(.crowd) == .crowd)
    }

    @Test func crowdFoldersKeepTheirPlainName() {
        #expect(Mode.crowd.folderTail == "")
        #expect(Mode.comedian.folderTail == "_comedian")
    }

    @Test func showsFromBeforeModesAreCrowdShows() throws {
        let old = #"{"id":"2026-12-11_2000","started":"2026-12-11T19:00:00Z","look":{"preset":"club","strength":0.7,"crop":true,"exposure":0},"photos":[],"laughs":0,"saved":{}}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let show = try decoder.decode(ShowRecord.self, from: Data(old.utf8))
        #expect(show.mode == nil)
        #expect(show.kind == .crowd)
    }

    @Test func photosCarryTheModesSubject() {
        let photo = PhotoRecord(id: "a", laugh: 1, taken: Date(), score: 0.5, laughing: 2, faces: [])
        let crowd = ShowRecord(id: "x", started: Date())
        let stage = ShowRecord(id: "y", started: Date(), mode: .comedian)
        #expect(LookEngine.keywords(photo: photo, show: crowd).contains("audience"))
        #expect(LookEngine.keywords(photo: photo, show: crowd).contains("Comedy Cam"))
        #expect(LookEngine.keywords(photo: photo, show: stage).contains("comedian"))
        #expect(!LookEngine.keywords(photo: photo, show: stage).contains("audience"))
        #expect(LookEngine.caption(photo: photo, show: stage).hasPrefix("On stage at IN YOUR FACE Comedy"))
    }
}
