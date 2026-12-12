import SwiftUI

/// What the app shows when it is opened: upright, and one question.
/// The answer sets the mode and turns the screen the way that mode is shot.
struct WelcomeView: View {
    @EnvironmentObject private var show: Show

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Image("Logo").resizable().scaledToFit().frame(width: 112, height: 112).clipShape(Circle())
                Text("Comedy Cam").font(Brand.poster(44)).textCase(.uppercase).kerning(0.8)
                    .foregroundStyle(Brand.cream).lineLimit(1).minimumScaleFactor(0.6)
                    .padding(.top, 14)
                Text("Who is the camera for tonight?")
                    .font(.subheadline).foregroundStyle(Brand.muted)
                    .padding(.top, 2)
                VStack(spacing: 12) {
                    ForEach(Mode.built, id: \.self) { mode in
                        ModeDoor(mode: mode) { show.enter(mode) }
                    }
                }
                .padding(.top, 28)
                Spacer(minLength: 0)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Brand.pad)
        }
        .statusBarHidden()
        .onAppear { Turning.allow(.portrait) }
    }
}

/// The welcome screen until a mode is chosen, then the show.
struct RootView: View {
    @EnvironmentObject private var show: Show

    var body: some View {
        if show.chosen || SelfTest.wanted { ShowView() } else { WelcomeView() }
    }
}
