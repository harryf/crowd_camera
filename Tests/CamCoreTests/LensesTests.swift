import Testing
@testable import CamCore

@Suite struct LensesTests {
    /// As the iPhone 15 Pro Max reports itself (read on the phone).
    @Test func aPhoneWithALongLensAndOneSharpCrop() {
        let lenses = Lenses(switches: [2, 10], crops: [4], widest: true)
        #expect(lenses.base == 2)
        #expect(lenses.stops == [0.5, 1, 2, 5])
        #expect(lenses.reach == 5)
    }

    @Test func aSharpCropPastTheLongLensLengthensTheReach() {
        let lenses = Lenses(switches: [2, 8], crops: [4, 16], widest: true)
        #expect(lenses.stops == [0.5, 1, 2, 4, 8])
        #expect(lenses.reach == 8)
    }

    @Test func aPlainCameraHasOneStop() {
        #expect(Lenses.plain.stops == [1])
        #expect(Lenses.plain.reach == 1)
        #expect(Lenses(switches: [], crops: [2], widest: false).stops == [1, 2])
    }

    @Test func theSameZoomIsListedOnce() {
        #expect(Lenses(switches: [2, 10], crops: [4, 10], widest: true).stops == [0.5, 1, 2, 5])
    }
}
