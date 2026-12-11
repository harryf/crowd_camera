import AVFoundation
import Combine
import SwiftUI

struct ShowView: View {
    @StateObject private var show = Show()
    @State private var dark = false
    @State private var lastTouch = Date()
    @State private var brightnessBefore: CGFloat?
    private let tick = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(session: show.camera.session, live: show.running && !dark)
                .ignoresSafeArea()
                .opacity(show.running ? 1 : 0.25)

            VStack(spacing: 14) {
                topBar
                Spacer()
                if !show.note.isEmpty {
                    Text(show.note)
                        .font(.callout.weight(.semibold))
                        .padding(10)
                        .background(.red.opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
                }
                meter
                controls
            }
            .padding()

            if dark { darkScreen }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded { lastTouch = Date() })
        .onReceive(tick) { _ in
            if show.running, !dark, Date().timeIntervalSince(lastTouch) > 30 { setDark(true) }
        }
        .onChange(of: show.running) { _, running in
            lastTouch = Date()
            if !running { setDark(false) }
        }
    }

    private var topBar: some View {
        HStack {
            Label("\(show.laughs)", systemImage: "face.smiling")
            Label("\(show.kept)", systemImage: "photo.on.rectangle")
            Spacer()
            if show.hot { Label("Hot", systemImage: "thermometer.high").foregroundStyle(.orange) }
            Label("\(Int((show.battery * 100).rounded()))%", systemImage: "battery.50")
                .foregroundStyle(show.battery < 0.2 ? .red : .white)
        }
        .font(.headline.monospacedDigit())
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.black.opacity(0.5), in: Capsule())
    }

    /// The room's laugh level against the line that sets the camera off.
    private var meter: some View {
        GeometryReader { box in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.2))
                Capsule().fill(show.laughing ? Color.yellow : Color.white)
                    .frame(width: max(6, box.size.width * show.level))
                Rectangle().fill(.red).frame(width: 2)
                    .offset(x: box.size.width * show.threshold)
            }
        }
        .frame(height: 10)
        .animation(.linear(duration: 0.2), value: show.level)
        .accessibilityLabel("Laugh level")
    }

    private var controls: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                Picker("Lens", selection: Binding(get: { show.lens }, set: { show.switchLens(to: $0) })) {
                    ForEach(show.lenses) { Text($0.rawValue + "x").tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Sensitivity", selection: Binding(get: { show.sensitivity }, set: { show.setSensitivity($0) })) {
                    ForEach(Sensitivity.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            HStack(spacing: 12) {
                Stepper("Keep \(show.keepPerLaugh) per laugh", value: $show.keepPerLaugh, in: 1...6)
                    .disabled(show.running)
                Toggle("Sound", isOn: $show.recordSound)
                    .fixedSize()
                    .disabled(show.running)
            }
            .font(.subheadline)
            HStack(spacing: 20) {
                thumbnail
                Button {
                    if show.running { show.stop() } else { Task { await show.start() } }
                } label: {
                    Text(show.running ? "Stop" : "Start show")
                        .font(.title2.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .background(show.running ? Color.red : Color.yellow, in: Capsule())
                        .foregroundStyle(.black)
                }
                Button { show.shootNow() } label: {
                    Image(systemName: "camera.circle.fill").font(.system(size: 56))
                }
                .disabled(!show.running)
                .accessibilityLabel("Take a photo now")
            }
        }
        .padding(14)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 18))
        .tint(.yellow)
    }

    private var thumbnail: some View {
        Group {
            if let photo = show.lastPhoto {
                Image(uiImage: photo).resizable().scaledToFill()
            } else {
                Color.white.opacity(0.1)
            }
        }
        .frame(width: 60, height: 60)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityLabel("Last photo kept")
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

        /// Keeps the picture upright when the phone is turned or the lens changes.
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
