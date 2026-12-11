import CoreGraphics
import Foundation
import Testing
@testable import CrowdCore

@Suite struct ShowNameTests {
    private static let zurich = TimeZone(identifier: "Europe/Zurich")!

    private static func at(_ hour: Int, _ minute: Int = 0, day: Int = 17) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zurich
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private let brew = DiaryEvent(title: "Comedy Brew", start: at(20), end: at(22))

    @Test func emojisAndBracketsGo() {
        #expect(ShowName.clean("🎤 Comedy Brew [SOLD OUT] 🍺") == "Comedy Brew")
        #expect(ShowName.clean("[Robin's] Jokes, Jokes, Jokes 😂😂") == "Jokes, Jokes, Jokes")
        #expect(ShowName.clean("Tall Order - [EN]") == "Tall Order")
        #expect(ShowName.clean("Double Shot ☕️ 2 for 1") == "Double Shot 2 for 1")
        #expect(ShowName.clean("👨‍👩‍👧 Family show 🇨🇭 #3") == "Family show #3")
        #expect(ShowName.clean("🎤") == "")
    }

    @Test func aBracketWithNoEndStays() {
        #expect(ShowName.clean("Brew [open mic") == "Brew [open mic")
    }

    @Test func matchesFromAnHourBeforeToTwoHoursAfter() {
        #expect(ShowName.match([brew], at: Self.at(18, 59)) == nil)
        #expect(ShowName.match([brew], at: Self.at(19)) == brew)
        #expect(ShowName.match([brew], at: Self.at(21)) == brew)
        #expect(ShowName.match([brew], at: Self.at(23, 59)) == brew)
        #expect(ShowName.match([brew], at: Self.at(0, 1, day: 18)) == nil)
        #expect(ShowName.match([], at: Self.at(21)) == nil)
    }

    /// Two shows on one night: the slack of one never reaches into the other.
    @Test func aNeighbouringShowIsNotSwallowed() {
        let early = DiaryEvent(title: "Early", start: Self.at(18), end: Self.at(19, 30))
        let late = DiaryEvent(title: "Late", start: Self.at(20), end: Self.at(22))
        #expect(ShowName.match([early, late], at: Self.at(17, 30)) == early)
        #expect(ShowName.match([early, late], at: Self.at(19)) == early)
        // Between the two: the phone is being set up for the next one.
        #expect(ShowName.match([early, late], at: Self.at(19, 45)) == late)
        #expect(ShowName.match([early, late], at: Self.at(20, 30)) == late)
        #expect(ShowName.match([late, early], at: Self.at(23)) == late)
    }

    @Test func theFolderCarriesStartAndName() {
        #expect(ShowName.folder(title: "🎤 Comedy Brew [SOLD OUT]", start: Self.at(20), timeZone: Self.zurich) == "2026-12-17_2000 Comedy Brew")
        #expect(ShowName.folder(title: "Brew: Santa/Sinned?", start: Self.at(20), timeZone: Self.zurich) == "2026-12-17_2000 Brew Santa Sinned")
    }

    @Test func noNameGivesThePlainDateAndTime() {
        #expect(ShowName.folder(title: nil, start: Self.at(20, 7), timeZone: Self.zurich) == "2026-12-17_2007")
        #expect(ShowName.folder(title: "🎤 [x]", start: Self.at(20, 7), timeZone: Self.zurich) == "2026-12-17_2007")
    }

    /// Starting twice in one event's range gives one folder.
    @Test func twoStartsInOneShowShareAFolder() {
        let first = ShowName.match([brew], at: Self.at(19, 40))!
        let second = ShowName.match([brew], at: Self.at(21, 15))!
        #expect(ShowName.folder(title: first.title, start: first.start, timeZone: Self.zurich)
                == ShowName.folder(title: second.title, start: second.start, timeZone: Self.zurich))
    }

    @Test func aLongNameIsCut() {
        let name = ShowName.folder(title: String(repeating: "Very long show name ", count: 10), start: Self.at(20), timeZone: Self.zurich)
        #expect(name.count <= 16 + 48)
        #expect(!name.hasSuffix(" "))
    }

    @Test func theAlbumIsNamedAfterTheShow() {
        var show = ShowRecord(id: "x", started: Self.at(19, 40))
        show.place = "ROBIN's"
        #expect(show.albumTitle.hasSuffix("ROBIN's"))
        show.title = "Comedy Brew"
        show.showStart = Self.at(20)
        #expect(show.albumTitle.hasSuffix("Comedy Brew"))
        #expect(!show.albumTitle.contains("ROBIN's"))
    }

    @Test func oldShowFilesStillRead() throws {
        let old = #"{"id":"2026-12-11_1218","laughs":3,"look":{"crop":true,"exposure":0,"preset":"club","strength":0.7},"photos":[],"saved":{},"started":"2026-12-11T11:18:00Z"}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let show = try decoder.decode(ShowRecord.self, from: Data(old.utf8))
        #expect(show.title == nil && show.shared == nil && show.laughs == 3)
    }

    /// A show carried on after a stop gets seat numbers above the old ones.
    @Test func seatsCarryOnAboveTheOldNumbers() {
        let earlier = [PhotoRecord(id: "a", laugh: 1, taken: Self.at(20), score: 1, laughing: 2, faces: [], stars: [0, 4]),
                       PhotoRecord(id: "b", laugh: 2, taken: Self.at(20), score: 1, laughing: 1, faces: [], stars: nil)]
        #expect(Seats.next(after: earlier) == 5)
        #expect(Seats.next(after: []) == 0)
        var seats = Seats(first: 5)
        let box = CGRect(x: 0.4, y: 0.4, width: 0.1, height: 0.1)
        #expect(seats.place([box], zoom: 1) == [5])
        #expect(seats.place([box, CGRect(x: 0.8, y: 0.4, width: 0.1, height: 0.1)], zoom: 1) == [5, 6])
    }
}
