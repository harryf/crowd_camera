import ImageIO
import SwiftUI
import UIKit

/// Runs a show: hears a laugh, takes a burst, keeps the best, saves them.
@MainActor
final class Show: ObservableObject {
    @Published var running = false
    @Published var level = 0.0
    @Published var laughing = false
    @Published var laughs = 0
    @Published var kept = 0
    @Published var taken = 0
    @Published var battery = 1.0
    @Published var hot = false
    @Published var note = ""
    @Published var lastPhoto: UIImage?

    @AppStorage("lens") var lens: Lens = .wide
    @AppStorage("sensitivity") var sensitivity: Sensitivity = .medium
    @AppStorage("keepPerLaugh") var keepPerLaugh = 2
    @AppStorage("recordSound") var recordSound = true

    let camera = Camera()
    let lenses = Camera.available()
    private let listener = Listener()
    private let album = PhotoAlbum()
    private var trigger = LaughTrigger()
    private var log: ShowLog?
    private var burst: Task<Void, Never>?
    private var batteryTimer: Timer?

    /// Shots in one laugh: at least `fewest` even if the laugh is short,
    /// at most `most`, one every `gap`.
    private let fewest = 3
    private var most: Int { hot ? 3 : 6 }
    private let gap: Duration = .milliseconds(280)

    var threshold: Double { sensitivity.on }

    func start() async {
        guard !running else { return }
        note = ""
        guard await Camera.allowed() else { note = "Camera access is off. Settings, Crowd Camera."; return }
        guard await Listener.allowed() else { note = "Microphone access is off. Settings, Crowd Camera."; return }
        guard await PhotoAlbum.allowed() else { note = "Photos access is off. Settings, Crowd Camera."; return }
        do {
            try await camera.start(lens: lens)
            let log = ShowLog()
            self.log = log
            trigger = LaughTrigger(sensitivity: sensitivity)
            try listener.start(record: recordSound ? log.soundFile : nil,
                               onSound: { [weak self] sound in Task { @MainActor in self?.heard(sound) } },
                               onFailure: { [weak self] text in Task { @MainActor in self?.note = text } })
        } catch {
            note = "Could not start: \(error.localizedDescription)"
            camera.stop()
            return
        }
        laughs = 0; kept = 0; taken = 0
        running = true
        UIApplication.shared.isIdleTimerDisabled = true
        UIDevice.current.isBatteryMonitoringEnabled = true
        readBattery()
        batteryTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.readBattery() }
        }
        log?.write("start", ["lens": lens.rawValue, "sensitivity": sensitivity.rawValue, "keep": keepPerLaugh,
                             "battery": battery])
    }

    func stop() {
        guard running else { return }
        running = false
        laughing = false
        level = 0
        batteryTimer?.invalidate()
        listener.stop()
        camera.stop()
        UIApplication.shared.isIdleTimerDisabled = false
        readBattery()
        log?.write("stop", ["laughs": laughs, "taken": taken, "kept": kept, "battery": battery])
        log?.close()
        log = nil
    }

    func switchLens(to lens: Lens) {
        self.lens = lens
        guard running else { return }
        Task {
            do { try await camera.start(lens: lens) } catch { note = "Lens: \(error.localizedDescription)" }
        }
    }

    func setSensitivity(_ value: Sensitivity) {
        sensitivity = value
        trigger.sensitivity = value
    }

    /// The shutter button: one photo, kept whatever is on it.
    func shootNow() {
        guard running else { return }
        Task {
            do {
                let photo = try await camera.shoot()
                try await album.save(photo)
                taken += 1; kept += 1
                lastPhoto = Self.small(photo, side: 300).map { UIImage(cgImage: $0) }
                log?.write("manual")
            } catch {
                note = "Photo: \(error.localizedDescription)"
            }
        }
    }

    private func heard(_ sound: RoomSound) {
        guard running else { return }
        level = sound.reaction
        for event in trigger.feed(sound) {
            switch event {
            case .started:
                laughing = true
                laughs += 1
                log?.write("laugh", ["level": sound.reaction, "laugh": sound.laugh, "cheer": sound.cheer])
                if burst == nil { burst = Task { await self.shootBurst(number: self.laughs) } }
            case .ended:
                laughing = false
            }
        }
    }

    private func shootBurst(number: Int) async {
        defer { burst = nil }
        var photos: [Data] = []
        while running, photos.count < most, laughing || photos.count < fewest {
            do {
                photos.append(try await camera.shoot())
                taken += 1
            } catch {
                log?.write("shot_failed", ["error": "\(error)"])
                break
            }
            try? await Task.sleep(for: gap)
        }
        guard !photos.isEmpty else { return }

        let shots = await Task.detached(priority: .utility) {
            photos.map { data -> ScoredShot in
                guard let image = Self.small(data, side: 1800) else { return ScoredShot(faces: []) }
                return (try? FaceScorer.score(image)) ?? ScoredShot(faces: [])
            }
        }.value
        let scores = shots.map(\.score)
        let chosen = BurstPicker(keep: keepPerLaugh).pick(scores)
        for index in chosen {
            do {
                try await album.save(photos[index])
                kept += 1
            } catch {
                note = "Saving failed: \(error.localizedDescription)"
            }
        }
        if let best = chosen.first {
            lastPhoto = Self.small(photos[best], side: 300).map { UIImage(cgImage: $0) }
        }
        log?.write("burst", ["laugh": number, "shots": photos.count,
                             "scores": scores.map { ($0 * 100).rounded() / 100 },
                             "faces": shots.map(\.faces.count), "laughing": shots.map(\.laughing),
                             "kept": chosen, "battery": battery])
    }

    private func readBattery() {
        let value = Double(UIDevice.current.batteryLevel)
        if value >= 0 { battery = value }
        let state = ProcessInfo.processInfo.thermalState
        hot = state == .serious || state == .critical
        if running { log?.write("health", ["battery": battery, "thermal": state.rawValue]) }
    }

    /// A smaller copy with the photo's rotation applied, for scoring and thumbnails.
    nonisolated static func small(_ photo: Data, side: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(photo as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
