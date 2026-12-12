import AVFoundation
import Foundation

/// A stepped run for a camera that goes black: a bare session, then one
/// camera call at a time, with a reading of the live frames after each.
/// The first step that reads FLAT names the call that broke the camera.
/// `scripts/selftest.sh probe`; add `nosignals`, `noquiet` or `nozoom` to
/// leave a step out. Uses none of `Camera`, so it also shows whether a
/// plain session is enough to break it.
final class Probe: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let frames = AVCaptureVideoDataOutput()
    private let photos = AVCapturePhotoOutput()
    private let frameQueue = DispatchQueue(label: "probe.frames")
    private let lock = NSLock()
    private var seen = 0
    private var mean = 0.0
    private var spread = 0.0
    private var darkest = 0
    private var brightest = 0
    private var waiting: DispatchSemaphore?
    private var photoNote = ""
    private var number = 0

    static func go() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            Thread.detachNewThread {
                Probe().run()
                done.resume()
            }
        }
    }

    /// Every camera of the phone alone, on a bare session, three seconds
    /// each: which of them hand out a live picture.
    static func cams() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            Thread.detachNewThread {
                let types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .builtInUltraWideCamera, .builtInTelephotoCamera, .builtInTripleCamera, .builtInTrueDepthCamera]
                let found = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified).devices
                // Front first: it shares nothing with the back lenses but the processor.
                for device in found.sorted(by: { $0.position == .front && $1.position != .front }) {
                    for preset in [AVCaptureSession.Preset.photo, .high] {
                        Probe().alone(device, preset: preset)
                    }
                }
                done.resume()
            }
        }
    }

    private func alone(_ device: AVCaptureDevice, preset: AVCaptureSession.Preset) {
        let side = device.position == .front ? "front" : "back"
        let name = side + " " + device.deviceType.rawValue.replacingOccurrences(of: "AVCaptureDeviceTypeBuiltIn", with: "") + ", " + preset.rawValue.replacingOccurrences(of: "AVCaptureSessionPreset", with: "")
        guard let input = try? AVCaptureDeviceInput(device: device) else {
            say("cam " + name + ": no input")
            return
        }
        session.beginConfiguration()
        if session.canSetSessionPreset(preset) { session.sessionPreset = preset }
        if session.canAddInput(input) { session.addInput(input) }
        frames.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        frames.setSampleBufferDelegate(self, queue: frameQueue)
        if session.canAddOutput(frames) { session.addOutput(frames) }
        session.commitConfiguration()
        session.startRunning()
        Thread.sleep(forTimeInterval: 3)
        say("cam " + name + ": " + reading() + " | " + sight(device))
        session.stopRunning()
        Thread.sleep(forTimeInterval: 0.5)
    }

    private func say(_ text: String) {
        print("selftest: probe \(text)")
        fflush(stdout)
    }

    // MARK: Frames

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return }
        let width = CVPixelBufferGetWidthOfPlane(buffer, 0)
        let height = CVPixelBufferGetHeightOfPlane(buffer, 0)
        let row = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        var sum = 0.0, squares = 0.0, n = 0.0
        var low = 255, high = 0
        var y = 0
        while y < height {
            var x = 0
            while x < width {
                let value = Int(bytes[y * row + x])
                sum += Double(value)
                squares += Double(value * value)
                n += 1
                if value < low { low = value }
                if value > high { high = value }
                x += 8
            }
            y += 8
        }
        guard n > 0 else { return }
        let average = sum / n
        lock.lock()
        seen += 1
        mean = average
        spread = max(0, squares / n - average * average).squareRoot()
        darkest = low
        brightest = high
        lock.unlock()
    }

    /// The frames since the last reading: how many, and the brightness of
    /// the newest. A live sensor always has noise; a spread of 0 is a dead
    /// picture, whatever the lens points at.
    private func reading() -> String {
        lock.lock()
        defer { seen = 0; lock.unlock() }
        if seen == 0 { return "NO FRAMES" }
        let verdict = spread < 0.05 ? "FLAT" : "live"
        return "\(verdict), \(seen) frames, brightness \((mean * 10).rounded() / 10), spread \((spread * 100).rounded() / 100), \(darkest) to \(brightest)"
    }

    private func sight(_ device: AVCaptureDevice) -> String {
        func two(_ x: Double) -> String { "\((x * 100).rounded() / 100)" }
        let lens = device.activePrimaryConstituent?.deviceType.rawValue.replacingOccurrences(of: "AVCaptureDeviceTypeBuiltIn", with: "") ?? "?"
        let shutter = device.exposureDuration.seconds > 0 ? Int((1 / device.exposureDuration.seconds).rounded()) : 0
        let state = "heat " + device.systemPressureState.level.rawValue + (session.isInterrupted ? ", INTERRUPTED" : "") + (session.isRunning ? "" : ", NOT RUNNING")
        return state + ", lens \(lens), zoom \(two(Double(device.videoZoomFactor))), f/\(two(Double(device.lensAperture))), ISO \(Int(device.iso)), 1/\(shutter), off by \(two(Double(device.exposureTargetOffset)))"
    }

    private func step(_ name: String, on device: AVCaptureDevice, hold: Double = 4, _ change: () -> Void = {}) {
        number += 1
        change()
        Thread.sleep(forTimeInterval: hold)
        say("\(number) \(name): \(reading()) | \(sight(device))")
    }

    private func set(_ device: AVCaptureDevice, _ change: (AVCaptureDevice) -> Void) {
        guard (try? device.lockForConfiguration()) != nil else {
            say("could not lock the camera")
            return
        }
        change(device)
        device.unlockForConfiguration()
    }

    // MARK: Photos

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error {
            photoNote = "error \(error.localizedDescription)"
        } else {
            photoNote = "\((photo.fileDataRepresentation()?.count ?? 0) / 1024) KB"
        }
        waiting?.signal()
    }

    /// One photo; its size tells a real picture (hundreds of KB) from a
    /// black one (about 12 KB).
    private func shoot(quick: Bool, quiet: Bool) -> String {
        let settings: AVCapturePhotoSettings
        if photos.availablePhotoCodecTypes.contains(.hevc) {
            settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
        } else {
            settings = AVCapturePhotoSettings()
        }
        settings.flashMode = .off
        if quiet, #available(iOS 18.0, *), photos.isShutterSoundSuppressionSupported {
            settings.isShutterSoundSuppressionEnabled = true
        }
        settings.photoQualityPrioritization = quick ? .speed : .balanced
        settings.maxPhotoDimensions = photos.maxPhotoDimensions
        let done = DispatchSemaphore(value: 0)
        waiting = done
        photoNote = "no answer"
        photos.capturePhoto(with: settings, delegate: self)
        _ = done.wait(timeout: .now() + 10)
        return "photo \(quick ? "quick" : "balanced")\(quiet ? ", sound off" : "") \(photoNote)"
    }

    // MARK: The run

    private func run() {
        let leave = Set(CommandLine.arguments)
        var found: AVCaptureDevice?
        for type in [AVCaptureDevice.DeviceType.builtInTripleCamera, .builtInDualWideCamera, .builtInWideAngleCamera] {
            if let device = AVCaptureDevice.default(type, for: .video, position: .back) {
                found = device
                break
            }
        }
        guard let device = found, let input = try? AVCaptureDeviceInput(device: device) else {
            say("no camera")
            return
        }
        var one = 1.0
        if device.constituentDevices.first?.deviceType == .builtInUltraWideCamera,
           let first = device.virtualDeviceSwitchOverVideoZoomFactors.first {
            one = Double(truncating: first)
        }
        func zoom(_ times: Double) {
            set(device) {
                let wanted = CGFloat(times * one)
                $0.videoZoomFactor = min($0.maxAvailableVideoZoomFactor, max($0.minAvailableVideoZoomFactor, wanted))
            }
        }

        session.beginConfiguration()
        session.sessionPreset = .photo
        if session.canAddInput(input) { session.addInput(input) }
        frames.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        frames.alwaysDiscardsLateVideoFrames = true
        frames.setSampleBufferDelegate(self, queue: frameQueue)
        if session.canAddOutput(frames) { session.addOutput(frames) }
        session.commitConfiguration()
        // Anything the system says about taking the camera away.
        let centre = NotificationCenter.default
        _ = centre.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: nil) { [weak self] note in
            let why = note.userInfo?[AVCaptureSessionInterruptionReasonKey].map { "\($0)" } ?? "?"
            self?.say("NOTE interrupted, reason " + why)
        }
        _ = centre.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: nil) { [weak self] _ in
            self?.say("NOTE interruption ended")
        }
        _ = centre.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { [weak self] note in
            let what = (note.userInfo?[AVCaptureSessionErrorKey] as? NSError).map { "\($0.domain) \($0.code) " + $0.localizedDescription } ?? "?"
            self?.say("NOTE runtime error " + what)
        }
        session.startRunning()
        say("start: \(device.deviceType.rawValue), 1x is zoom \(one)")

        step("bare session", on: device)
        step("bare session, 4 s more", on: device)
        step("zoom to 1x", on: device) { zoom(1) }
        step("photo output added", on: device) {
            session.beginConfiguration()
            if session.canAddOutput(photos) { session.addOutput(photos) }
            photos.maxPhotoQualityPrioritization = .balanced
            let sizes = device.activeFormat.supportedMaxPhotoDimensions.sorted { $0.width < $1.width }
            if let size = sizes.first(where: { $0.width >= 4000 }) ?? sizes.last { photos.maxPhotoDimensions = size }
            if photos.isZeroShutterLagSupported { photos.isZeroShutterLagEnabled = true }
            if photos.isResponsiveCaptureSupported { photos.isResponsiveCaptureEnabled = true }
            if photos.isFastCapturePrioritizationSupported { photos.isFastCapturePrioritizationEnabled = true }
            session.commitConfiguration()
        }
        step("shutter no slower than 1/120, exposure and focus continuous", on: device) {
            set(device) {
                let quick = CMTime(value: 1, timescale: 120)
                if quick >= $0.activeFormat.minExposureDuration, quick <= $0.activeFormat.maxExposureDuration {
                    $0.activeMaxExposureDuration = quick
                }
                if $0.isExposureModeSupported(.continuousAutoExposure) { $0.exposureMode = .continuousAutoExposure }
                if $0.isFocusModeSupported(.continuousAutoFocus) { $0.focusMode = .continuousAutoFocus }
            }
        }
        step("15 frames a second", on: device) {
            set(device) {
                let slow = CMTime(value: 1, timescale: 15)
                $0.activeVideoMinFrameDuration = slow
                $0.activeVideoMaxFrameDuration = slow
            }
        }
        if !leave.contains("nozoom") {
            for times in [2.0, 4.0, 8.0, 1.0] {
                step("zoom to \(times)x", on: device, hold: 3) { zoom(times) }
            }
        }
        say(shoot(quick: false, quiet: false))
        step("after a balanced photo", on: device, hold: 3)
        say(shoot(quick: true, quiet: false))
        step("after a quick photo", on: device, hold: 3)

        if !leave.contains("nosignals"), #available(iOS 27.0, *) {
            let offered = device.supportedExposureSignals
            if offered.isEmpty {
                say("exposure signals: none on offer")
            } else {
                step("exposure signals cut to motion and flicker", on: device) {
                    set(device) {
                        $0.automaticallyEnablesExposureSignals = false
                        $0.enabledExposureSignals = offered.intersection([.subjectMotion, .flicker])
                    }
                }
                step("signals cut, 8 s more", on: device, hold: 8)
                say(shoot(quick: false, quiet: false))
                say(shoot(quick: true, quiet: false))
                step("after two photos with the signals cut", on: device, hold: 3)
            }
        }
        if !leave.contains("noquiet") {
            say(shoot(quick: false, quiet: true))
            step("after a balanced photo, sound off", on: device, hold: 3)
            say(shoot(quick: true, quiet: true))
            step("after a quick photo, sound off", on: device, hold: 3)
            say(shoot(quick: true, quiet: true))
            say(shoot(quick: true, quiet: true))
            step("after two more quick photos, sound off", on: device, hold: 8)
        }
        if !leave.contains("nozoom") {
            for times in [2.0, 8.0, 1.0] {
                step("zoom to \(times)x again", on: device, hold: 3) { zoom(times) }
            }
        }
        step("at rest, 8 s", on: device, hold: 8)
        session.stopRunning()
        say("session stopped")
    }
}
