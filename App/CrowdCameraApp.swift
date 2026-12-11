import SwiftUI

@main
struct CrowdCameraApp: App {
    @StateObject private var store: ShowStore
    @StateObject private var show: Show
    @StateObject private var handover: Handover

    init() {
        let store = ShowStore()
        _store = StateObject(wrappedValue: store)
        _show = StateObject(wrappedValue: Show(store: store))
        _handover = StateObject(wrappedValue: Handover(store: store))
    }

    var body: some Scene {
        WindowGroup {
            ShowView()
                .environmentObject(store)
                .environmentObject(show)
                .environmentObject(handover)
                .preferredColorScheme(.dark)
                .persistentSystemOverlays(.hidden)
                .tint(.yellow)
        }
    }
}
