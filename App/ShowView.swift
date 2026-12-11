import AVFoundation
import Combine
import SwiftUI

/// The show screen: the picture, three buttons, and a black screen once the
/// show runs. Everything else is behind the two icons at the top.
struct ShowView: View {
    @EnvironmentObject private var show: Show
    @EnvironmentObject private var store: ShowStore
    @EnvironmentObject private var handover: Handover
    @State private var dark = false
    @State private var lastTouch = Date()
    @State private var brightnessBefore: CGFloat?
    @State private var settingsOpen = false
    @State private var showsOpen = false
    @State private var review: Shown?
    private let tick = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

    struct Shown: Identifiable { let id: String }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(session: show.camera.session, live: show.active && !dark)
                .ignoresSafeArea()
                .opacity(show.phase == .running || show.phase == .framing ? 1 : 0.2)

            VStack(spacing: 14) {
                topBar
                Spacer()
                if !show.active, !show.word.isEmpty {
                    Text(show.word).font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(.black.opacity(0.5), in: Capsule())
                }
                if !show.note.isEmpty {
                    Text(show.note)
                        .font(.callout.weight(.semibold))
                        .padding(10)
                        .background(.red.opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
                }
                if show.phase == .countdown {
                    Text("\(show.count)")
                        .font(.system(size: 150, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white)
                        .accessibilityLabel("Starting in \(show.count) seconds")
                    Spacer()
                }
                if show.active {
                    if !show.showTitle.isEmpty {
                        Text(show.showTitle).font(.footnote.weight(.semibold)).lineLimit(1)
                            .padding(.horizontal, 12).padding(.vertical, 4)
                            .background(.black.opacity(0.5), in: Capsule())
                    }
                    Text(status).font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(.black.opacity(0.5), in: Capsule())
                    if show.phase != .countdown { meter }
                }
                buttons
            }
            .padding()

            if dark { darkScreen }
        }
        .statusBarHidden()
        .simultaneousGesture(TapGesture().onEnded { lastTouch = Date() })
        .onReceive(tick) { _ in
            if show.phase == .running, !dark, !settingsOpen, Date().timeIntervalSince(lastTouch) > 30 { setDark(true) }
        }
        .onChange(of: show.phase) { _, phase in
            lastTouch = Date()
            if phase != .running { setDark(false) }
        }
        .onChange(of: show.finished) { _, id in
            guard let id else { return }
            show.finished = nil
            review = Shown(id: id)
            if show.saveToPhotos { Task { await handover.saveToPhotos(id) } }
        }
        // The show is shot with the phone on its side. Settings and photos
        // may be read either way up.
        .onChange(of: settingsOpen || showsOpen || review != nil) { _, reading in
            Turning.allow(reading ? .allButUpsideDown : .landscape)
        }
        .sheet(isPresented: $settingsOpen) { SettingsView() }
        .sheet(isPresented: $showsOpen) { ShowsView() }
        .sheet(item: $review) { shown in NavigationStack { ReviewView(showID: shown.id) } }
    }

    private var status: String {
        switch show.phase {
        case .idle: return ""
        case .countdown: return "Put the phone in place. It starts once it stands still."
        case .framing: return show.moving ? "Moved, waiting" : "Finding the crowd"
        case .paused: return "Paused"
        case .stopping: return "Stopping"
        case .running:
            if show.moving { return "Moved, waiting" }
            if show.music { return "Music, waiting" }
            return show.learning ? "Learning the room" : (show.laughing ? "Laugh" : "Listening")
        }
    }

    private var topBar: some View {
        HStack(spacing: 14) {
            if show.active, show.phase != .countdown {
                Label("\(show.laughs)", systemImage: "face.smiling")
                Label("\(show.kept)", systemImage: "photo.on.rectangle")
                if show.hot { Image(systemName: "thermometer.high").foregroundStyle(.orange) }
                Label("\(Int((show.battery * 100).rounded()))%", systemImage: batteryIcon)
                    .foregroundStyle(show.battery < 0.2 ? .red : .white)
            } else {
                Text("Crowd Camera").font(.headline)
            }
            Spacer()
            if show.phase == .running || show.phase == .framing {
                Button { show.shootNow() } label: { Image(systemName: "camera") }
                    .accessibilityLabel("Take a photo now")
            }
            Button { showsOpen = true } label: { Image(systemName: "photo.stack") }
                .accessibilityLabel("Shows and photos")
            Button { settingsOpen = true } label: { Image(systemName: "gearshape") }
                .accessibilityLabel("Settings")
        }
        .font(.headline.monospacedDigit())
        .labelStyle(.titleAndIcon)
        .lineLimit(1)
        .foregroundStyle(.white)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(.black.opacity(0.5), in: Capsule())
    }

    private var batteryIcon: String {
        if show.charging { return "battery.100percent.bolt" }
        switch show.battery {
        case ..<0.13: return "battery.0percent"
        case ..<0.38: return "battery.25percent"
        case ..<0.63: return "battery.50percent"
        case ..<0.88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    /// The room's laugh level against the line that sets the camera off.
    private var meter: some View {
        GeometryReader { box in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.2))
                Capsule().fill(show.laughing ? Color.yellow : Color.white)
                    .frame(width: max(6, box.size.width * show.level))
                Rectangle().fill(.red).frame(width: 2)
                    .offset(x: box.size.width * show.line)
            }
        }
        .frame(height: 8)
        .animation(.linear(duration: 0.2), value: show.level)
        .accessibilityLabel("Laugh level")
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            big("Start", color: .yellow, on: show.phase == .idle) { Task { await show.start() } }
            big(show.phase == .paused ? "Resume" : "Pause", color: .white,
                on: show.phase == .running || show.phase == .paused || show.phase == .framing) {
                if show.phase == .paused { Task { await show.resume() } } else { show.pause() }
            }
            big("Stop", color: .red, on: show.active && show.phase != .stopping) { Task { await show.stop() } }
        }
    }

    private func big(_ title: String, color: Color, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.title3.weight(.bold))
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(color.opacity(on ? 1 : 0.25), in: RoundedRectangle(cornerRadius: 16))
                .foregroundStyle(.black)
        }
        .disabled(!on)
    }

    /// Black screen for the show: saves the battery and does not light the room.
    private var darkScreen: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 8) {
                Text("\(show.laughs) laughs, \(show.kept) photos")
                Text("Tap to wake").font(.footnote)
            }
            .font(.headline.monospacedDigit())
            .foregroundStyle(.white.opacity(0.28))
        }
        .onTapGesture {
            lastTouch = Date()
            setDark(false)
        }
    }

    private func setDark(_ on: Bool) {
        guard on != dark else { return }
        dark = on
        guard let screen = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen else { return }
        if on {
            brightnessBefore = screen.brightness
            screen.brightness = 0.02
        } else if let before = brightnessBefore {
            screen.brightness = before
            brightnessBefore = nil
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var show: Show
    @EnvironmentObject private var diary: Diary
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Laugh level", selection: Binding(get: { show.sensitivity }, set: { show.setSensitivity($0) })) {
                        Text("Automatic").tag(Sensitivity.auto)
                        Text("Only big laughs").tag(Sensitivity.low)
                        Text("Medium").tag(Sensitivity.medium)
                        Text("Every chuckle").tag(Sensitivity.high)
                    }
                    Picker("Zoom", selection: Binding(get: { show.zoom }, set: { show.setZoom($0) })) {
                        Text("Automatic").tag(0.0)
                        ForEach(show.zoomStops, id: \.self) { stop in
                            Text(stop == stop.rounded() ? "\(Int(stop))x" : "\(stop, specifier: "%.1f")x").tag(stop)
                        }
                    }
                } header: { Text("Listening and framing") } footer: {
                    Text("Automatic learns the room for two minutes and keeps adjusting, so a cold first half and a loud second half both give photos. Automatic zoom looks at the crowd for 12 seconds at the start and after each pause.")
                }
                Section {
                    Stepper(show.countdown == 0 ? "No wait" : "Wait at most \(show.countdown) s",
                            value: $show.countdown, in: 0...Countdown.longest, step: 5)
                } header: { Text("Start and Resume") } footer: {
                    Text("After a tap on Start or Resume the app waits for the phone to be put in its place: it begins once the phone has stood still for 3 seconds, or when the count runs out. Stop during the count calls it off. If the phone is knocked or moved during a show, photos wait until it stands again; at a new angle the app finds the crowd again and counts it as a new position.")
                }
                Section {
                    Stepper("Keep \(show.keepPerLaugh) per laugh", value: $show.keepPerLaugh, in: 1...6)
                    Stepper("At most \(show.photoLimit) per show", value: $show.photoLimit, in: 50...500, step: 25)
                } header: { Text("How many photos") } footer: {
                    Text("Past the limit the weakest photo of the show is dropped each time a better one comes in. 150 photos are about 400 MB.")
                }
                Section {
                    if diary.allowed {
                        Picker("Calendar", selection: Binding(get: { diary.chosen }, set: { diary.choose($0) })) {
                            Text("None").tag("")
                            ForEach(diary.calendars) { calendar in
                                Text(calendar.account.isEmpty ? calendar.title : "\(calendar.title) (\(calendar.account))")
                                    .tag(calendar.id)
                            }
                            if !diary.chosen.isEmpty, !diary.calendars.contains(where: { $0.id == diary.chosen }) {
                                Text(diary.chosenTitle.isEmpty ? "Chosen calendar" : diary.chosenTitle).tag(diary.chosen)
                            }
                        }
                    } else if diary.refused {
                        Text("Calendar access is off. Settings, Crowd Camera, Calendars: Full Access.")
                            .foregroundStyle(.secondary)
                    } else {
                        Button("Choose a calendar") { Task { await diary.open() } }
                    }
                } header: { Text("Show names") } footer: {
                    Text("With a calendar chosen, a show started from 1 hour before an event to 2 hours after it takes the event's name and start time. Starting again in that time adds to the same show. With no event near, the show is named by date and time. The calendar is only read.")
                }
                Section {
                    Toggle("Copy to Photos when the show stops", isOn: $show.saveToPhotos)
                    Toggle("Record the room sound", isOn: $show.recordSound)
                } footer: {
                    Text("Off, the photos stay in the app until you share or delete them. On, they are also copied into the folder Crowd Camera in Photos, one album per show. The sound is kept in the Files app for tuning.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .task { diary.list() }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// The live picture. Switched off while the screen is dark.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    let live: Bool

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.layer.session = session
        view.layer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {
        view.layer.connection?.isEnabled = live
        view.follow(session)
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        override var layer: AVCaptureVideoPreviewLayer { super.layer as! AVCaptureVideoPreviewLayer }
        private var coordinator: AVCaptureDevice.RotationCoordinator?
        private var watch: NSKeyValueObservation?
        private weak var device: AVCaptureDevice?

        /// Keeps the picture upright when the phone is turned.
        func follow(_ session: AVCaptureSession) {
            guard let current = (session.inputs.first as? AVCaptureDeviceInput)?.device, current !== device else { return }
            device = current
            let coordinator = AVCaptureDevice.RotationCoordinator(device: current, previewLayer: layer)
            self.coordinator = coordinator
            apply(coordinator.videoRotationAngleForHorizonLevelPreview)
            watch = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { [weak self] c, _ in
                let angle = c.videoRotationAngleForHorizonLevelPreview
                DispatchQueue.main.async { self?.apply(angle) }
            }
        }

        private func apply(_ angle: CGFloat) {
            guard let connection = layer.connection, connection.isVideoRotationAngleSupported(angle) else { return }
            connection.videoRotationAngle = angle
        }
    }
}
