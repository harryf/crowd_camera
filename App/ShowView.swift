import AVFoundation
import Combine
import SwiftUI

/// The show screen: the picture, three buttons, and a black screen once the
/// show runs. Everything else is behind the two icons at the top.
///
/// The screen is three fixed bands (top bar, status with the meter, buttons)
/// and one middle that takes what is left. Things come and go inside their
/// band, so nothing pushes the buttons around.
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

            VStack(spacing: 10) {
                topBar.frame(height: Brand.touch)
                middle.frame(maxWidth: .infinity, maxHeight: .infinity)
                statusRow.frame(minHeight: 34)
                meter.opacity(meterShown ? 1 : 0)
                buttons
            }
            .padding(.horizontal, Brand.pad).padding(.top, 10).padding(.bottom, 12)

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
        .sheet(item: $review) { shown in NavigationStack { ReviewView(showID: shown.id, closes: true) } }
    }

    private var status: (text: String, tone: Tone) {
        switch show.phase {
        case .idle: return ("", .quiet)
        case .countdown: return ("Put the phone in place. It starts once it stands still.", .loud)
        case .framing: return show.moving ? ("Moved, waiting", .wait) : ("Finding the crowd", .wait)
        case .paused: return ("Paused", .quiet)
        case .stopping: return ("Stopping", .quiet)
        case .running:
            if show.moving { return ("Moved, waiting", .wait) }
            if show.music { return ("Music, waiting", .wait) }
            if show.learning { return ("Learning the room", .wait) }
            return show.laughing ? ("Laugh", .loud) : ("Listening", .good)
        }
    }

    // MARK: top band

    private var topBar: some View {
        HStack(spacing: Brand.gap) {
            if show.active, show.phase != .countdown {
                Chip(icon: "face.smiling", text: "\(show.laughs)")
                    .accessibilityLabel("\(show.laughs) laughs")
                Chip(icon: "photo.on.rectangle", text: "\(show.kept)")
                    .accessibilityLabel("\(show.kept) photos")
                Chip(icon: batteryIcon, text: "\(Int((show.battery * 100).rounded()))%",
                     tone: show.battery < 0.2 && !show.charging ? .bad : .plain)
                    .accessibilityLabel("Battery \(Int((show.battery * 100).rounded())) percent")
                if show.hot { Chip(icon: "thermometer.high", text: "Hot", tone: .wait) }
            }
            Spacer(minLength: 0)
            if show.phase == .running || show.phase == .framing {
                RoundIcon(icon: "camera.fill", label: "Take a photo now") { show.shootNow() }
            }
            RoundIcon(icon: "photo.stack", label: "Shows and photos") { showsOpen = true }
            RoundIcon(icon: "gearshape.fill", label: "Settings") { settingsOpen = true }
        }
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

    // MARK: middle

    /// The part that gives: the count before a show, the name of the app
    /// when nothing runs, and the bare picture during a show.
    @ViewBuilder private var middle: some View {
        switch show.phase {
        case .countdown: CountRing(count: show.count, from: max(show.countdown, show.count, 1))
        case .idle: lockup
        default: Color.clear
        }
    }

    private var lockup: some View {
        HStack(spacing: 14) {
            Image("Logo").resizable().scaledToFit().frame(width: 64, height: 64).clipShape(Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text("Crowd Camera").font(Brand.poster(36)).textCase(.uppercase).kerning(0.8)
                    .foregroundStyle(Brand.cream)
                Text("Hears the laugh, takes the photo.").font(.subheadline).foregroundStyle(Brand.muted)
            }
            .lineLimit(1).minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: status band

    private var statusRow: some View {
        HStack(spacing: 10) {
            if !show.note.isEmpty {
                NoteBanner(text: show.note)
            } else if show.active {
                StatusPill(text: status.text, tone: status.tone)
            } else if !show.word.isEmpty {
                StatusPill(text: show.word, tone: .good)
            } else {
                Text("Stand the phone on its side, facing the crowd. Then Start.")
                    .font(.subheadline).foregroundStyle(Brand.muted).lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
            if show.active, !show.showTitle.isEmpty {
                Text(show.showTitle).font(Brand.poster(17)).textCase(.uppercase).kerning(0.5)
                    .foregroundStyle(Brand.cream).lineLimit(1)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Brand.glass, in: Capsule())
            }
        }
        .animation(.easeOut(duration: 0.2), value: status.text)
    }

    private var meterShown: Bool { show.phase == .running || show.phase == .framing || show.phase == .paused }

    /// The room's laugh level against the line that sets the camera off.
    private var meter: some View {
        GeometryReader { box in
            ZStack(alignment: .leading) {
                Capsule().fill(Brand.glass).overlay { Capsule().strokeBorder(Brand.faint, lineWidth: 1) }
                    .frame(height: 8)
                Capsule().fill(show.laughing ? Brand.yellow : Brand.cream)
                    .frame(width: max(8, box.size.width * show.level), height: 8)
                RoundedRectangle(cornerRadius: 1.5).fill(Brand.red).frame(width: 3, height: 14)
                    .offset(x: box.size.width * show.line - 1.5)
            }
            .frame(height: 14)
        }
        .frame(height: 14)
        .animation(.linear(duration: 0.2), value: show.level)
        .accessibilityLabel("Laugh level")
    }

    // MARK: buttons

    private var buttons: some View {
        HStack(spacing: 12) {
            BigButton(title: "Start", icon: "play.fill", on: show.phase == .idle) { Task { await show.start() } }
            if show.phase == .paused {
                BigButton(title: "Resume", icon: "play.fill") { Task { await show.resume() } }
            } else {
                BigButton(title: "Pause", icon: "pause.fill", kind: .quiet,
                          on: show.phase == .running || show.phase == .framing) { show.pause() }
            }
            BigButton(title: "Stop", icon: "stop.fill", kind: .danger,
                      on: show.active && show.phase != .stopping) { Task { await show.stop() } }
        }
    }

    /// Black screen for the show: saves the battery and does not light the room.
    private var darkScreen: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 6) {
                Text("\(show.laughs) laughs, \(show.kept) photos").font(Brand.poster(22)).textCase(.uppercase).kerning(0.6)
                Text("Tap to wake").font(.footnote)
            }
            .monospacedDigit()
            .foregroundStyle(Brand.cream.opacity(0.28))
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

/// The count before a show, with a ring that empties. It sizes itself to
/// the room it is given, so it can never push its neighbours away.
struct CountRing: View {
    let count: Int
    let from: Int

    var body: some View {
        GeometryReader { box in
            let side = min(box.size.width, box.size.height)
            ZStack {
                Circle().stroke(Brand.faint, lineWidth: 6)
                Circle().trim(from: 0, to: CGFloat(count) / CGFloat(max(1, from)))
                    .stroke(Brand.yellow, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: count)
                Text("\(count)").font(Brand.poster(side * 0.56)).monospacedDigit()
                    .foregroundStyle(Brand.cream)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.easeOut(duration: 0.25), value: count)
            }
            .padding(3)
            .frame(width: side, height: side)
            .position(x: box.size.width / 2, y: box.size.height / 2)
        }
        .accessibilityElement()
        .accessibilityLabel("Starting in \(count) seconds")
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
                Section {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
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
