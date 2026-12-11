import SwiftUI

@main
struct CrowdCameraApp: App {
    var body: some Scene {
        WindowGroup {
            ShowView()
                .preferredColorScheme(.dark)
                .statusBarHidden()
                .persistentSystemOverlays(.hidden)
        }
    }
}
