import CoreLocation
import ImageIO
import SwiftUI
import UIKit

/// Runs a show: learns the room, hears a laugh, takes a burst, keeps the best.
@MainActor
final class Show: ObservableObject {
    enum Phase { case idle, framing, running, paused, stopping }

    @Published var phase = Phase.idle
    @Published var level = 0.0
    @Published var line = Sensitivity.auto.on
    @Published var learning = false
    @Published var laughing = false
    /// Music is playing, or just was: no photos until somebody talks again.
    @Published var music = false
    @Published var laughs = 0
    @Published var kept = 0
    @Published var battery = 1.0
    @Published var charging = false
    /// A plain word after a show, such as "no photos this time".
    @Published var word = ""
    @Published var hot = false
    @Published var note = ""
    @Published var zoomNow = 1.0
    /// Set when a show stops, so the screen can open its photos.
    @Published var finished: String?

    @AppStorage("sensitivity") var sensitivity: Sensitivity = .auto
    /// 0 means work it out from the faces.
    @AppStorage("zoom") var zoom = 0.0
    @AppStorage("keepPerLaugh") var keepPerLaugh = 2
    @AppStorage("photoLimit") var photoLimit = 150
    @AppStorage("recordSound") var recordSound = true
    @AppStorage("saveToPhotos") var saveToPhotos = true

    let camera = Camera()
    let store: ShowStore
    let zoomStops = Camera.zoomStops()
    private let listener = Listener()
    private let locator = Locator()
    private var trigger = LaughTrigger()
    private var auto = AutoLevel()
    private var gate = MusicGate()
    private var seats = Seats()
    private var record: ShowRecord?
    private var burst: Task<Void, Never>?
    private var framing: Task<Void, Never>?
    private var batteryWatch: [NSObjectProtocol] = []
    private var healthTimer: Timer?
    private var clockStart = Date()

    /// Shots in one laugh: at least `fewest` even if the laugh is short,
    /// at most `most`, one every `gap`.
    private let fewest = 3
    private var most: Int { hot ? 3 : 6 }
    private let gap: Duration = .milliseconds(280)

    init(store: ShowStore) { self.store = store }

    var active: Bool { phase != .idle }

    // MARK: start, pause, stop

    func start() async {
        guard phase == .idle else { return }
        note = ""
        word = ""
        guard await Camera.allowed() else { note = "Camera access is off. Settings, Crowd Camera."; return }
        guard await Listener.allowed() else { note = "Microphone access is off. Settings, Crowd Camera."; return }
        let show = store.newShow()
        record = show
        laughs = 0; kept = 0
        clockStart = Date()
        auto = AutoLevel()
        gate = MusicGate()
        seats = Seats()
        trigger = LaughTrigger(on: sensitivity.on)
        line = trigger.on
        guard await open() else { store.delete(show); record = nil; return }

        UIApplication.shared.isIdleTimerDisabled = true
        watchBattery()
        readHealth()
        healthTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.readHealth() }
        }
        store.log(show, "start", ["sensitivity": sensitivity.rawValue, "zoom": zoom, "keep": keepPerLaugh,
                                  "limit": photoLimit, "battery": battery])
        Task { await self.findPlace() }
        frame()
    }

    func pause() {
        guard phase == .running || phase == .framing, let show = record else { return }
        close()
        phase = .paused
        store.log(show, "pause", ["battery": battery])
    }

    func resume() async {
        guard phase == .paused, let show = record else { return }
        guard await open() else { return }
        store.log(show, "resume", ["battery": battery])
        frame()
    }

    func stop() async {
        guard phase != .idle, phase != .stopping, var show = record else { return }
        let wasPaused = phase == .paused
        // The screen answers at once; the last burst may still be judged.
        phase = .stopping
        if !wasPaused { close() }
        await burst?.value
        show = record ?? show
        phase = .idle
        healthTimer?.invalidate()
        batteryWatch.forEach(NotificationCenter.default.removeObserver)
        batteryWatch = []
        UIApplication.shared.isIdleTimerDisabled = false
        readHealth()
        show.ended = Date()
        show.laughs = laughs
        store.save(show)
        store.log(show, "stop", ["laughs": laughs, "kept": show.photos.count, "battery": battery])
        store.closeLog(show)
        record = nil
        if show.photos.isEmpty {
            // Nothing to look at. A false start leaves no folder behind.
            word = "Stopped. No photos this time."
            if Date().timeIntervalSince(show.started) < 60 { store.delete(show) }
        } else {
            finished = show.id
        }
    }

    /// Camera and microphone on.
    private func open() async -> Bool {
        guard let show = record else { return false }
        do {
            try await camera.start(zoom: zoom > 0 ? zoom : 1)
            zoomNow = zoom > 0 ? zoom : 1
            try await listener.start(record: recordSound ? store.soundFile(show) : nil,
                               onSound: { [weak self] sound in Task { @MainActor in self?.heard(sound) } },
                               onFailure: { [weak self] text in Task { @MainActor in self?.note = text } })
            return true
        } catch {
            note = "Could not start: \(error.localizedDescription)"
            camera.stop()
            return false
        }
    }

    /// Camera and microphone off.
    private func close() {
        framing?.cancel()
        framing = nil
        listener.stop()
        camera.stop()
        laughing = false
        music = false
        level = 0
    }

    /// Looks at the crowd for a few seconds and zooms in to fit it. Runs at
    /// the start and after every pause, because people move.
    private func frame() {
        framing?.cancel()
        phase = .framing
        framing = Task {
            if zoom == 0 {
                let faces = await camera.watchFaces(seconds: 12)
                // Stopped, paused or started again meanwhile: not ours any more.
                guard !Task.isCancelled, phase == .framing else { return }
                let fit = (Framing.zoom(for: faces) * 10).rounded() / 10
                zoomNow = fit
                camera.setZoom(fit)
                if let show = record { store.log(show, "framing", ["faces": faces.count, "zoom": fit]) }
            }
            guard !Task.isCancelled, phase == .framing else { return }
            phase = .running
        }
    }

    private func findPlace() async {
        guard let found = await locator.find(), var show = record else { return }
        show.latitude = found.location.coordinate.latitude
        show.longitude = found.location.coordinate.longitude
        show.place = found.place
        // Photos taken meanwhile are already in `record`; keep them.
        show.photos = record?.photos ?? show.photos
        record = show
        store.save(show)
    }

    // MARK: settings that act at once

    func setSensitivity(_ value: Sensitivity) {
        sensitivity = value
        trigger.on = value.on
        line = trigger.on
        if value == .auto { auto = AutoLevel() }
    }

    func setZoom(_ value: Double) {
        zoom = value
        guard phase == .running || phase == .framing else { return }
        if value > 0 {
            zoomNow = value
            camera.setZoom(value)
        } else {
            frame()
        }
    }

    /// One photo by hand, kept whatever is on it.
    func shootNow() {
        guard phase == .running || phase == .framing else { return }
        Task {
            do {
                let data = try await camera.shoot()
                let shot = await Self.judge([data]).first ?? ScoredShot(faces: [])
                keep(data, shot: shot, laugh: 0, stars: nil, worths: shot.faces.map(\.worth))
            } catch {
                note = "Photo: \(error.localizedDescription)"
            }
        }
    }

    // MARK: listening

    private func heard(_ heardSound: RoomSound) {
        guard phase == .running || phase == .framing, let show = record else { return }
        // The show's own clock, so pauses do not confuse the timing.
        var sound = heardSound
        sound.time = Date().timeIntervalSince(clockStart)
        level = sound.reaction
        let held = gate.feed(sound)
        if held != music {
            music = held
            store.log(show, held ? "music" : "music_over", ["music": gate.music, "speech": gate.speech])
        }
        if sensitivity == .auto {
            // Music is not the room: it would only drag the line down.
            if !held { trigger.on = auto.feed(sound) }
            line = trigger.on
            learning = auto.isWarmingUp
        } else {
            learning = false
        }
        guard phase == .running else { return }
        for event in trigger.feed(sound, blocked: held) {
            switch event {
            case .started:
                laughing = true
                laughs += 1
                store.log(show, "laugh", ["n": laughs, "level": sound.reaction, "laugh": sound.laugh,
                                          "cheer": sound.cheer, "line": trigger.on])
                if burst == nil { burst = Task { await self.shootBurst(number: self.laughs) } }
            case .ended:
                laughing = false
            }
        }
    }

    private func shootBurst(number: Int) async {
        defer { burst = nil }
        var photos: [Data] = []
        while phase == .running, photos.count < most, laughing || photos.count < fewest {
            do {
                photos.append(try await camera.shoot())
            } catch {
                if let show = record { store.log(show, "shot_failed", ["error": "\(error)"]) }
                break
            }
            try? await Task.sleep(for: gap)
        }
        guard !photos.isEmpty, let show = record else { return }
        let light = camera.light
        let shots = await Self.judge(photos)
        let scores = shots.map(\.score)
        // Who is who, by seat, so the show does not fill up with one table.
        let zoom = zoomNow
        let places = shots.map { seats.place($0.faces.map(\.box), zoom: zoom) }
        let chosen = BurstPicker(keep: keepPerLaugh).pick(shots, seats: places,
                                                          counts: Variety.counts(record?.photos ?? show.photos))
        for pick in chosen {
            keep(photos[pick.index], shot: shots[pick.index], laugh: number, stars: pick.stars, worths: pick.worths)
        }
        store.log(show, "burst", ["laugh": number, "shots": photos.count,
                                  "scores": scores.map { ($0 * 100).rounded() / 100 },
                                  "faces": shots.map(\.faces.count), "laughing": shots.map(\.laughing),
                                  "kept": chosen.map(\.index), "stars": chosen.map(\.stars), "seats": seats.count,
                                  "iso": light.iso, "shutter": light.shutter,
                                  "zoom": zoomNow, "battery": battery])
    }

    /// Scores photos off the main thread.
    private static func judge(_ photos: [Data]) async -> [ScoredShot] {
        await Task.detached(priority: .utility) {
            photos.map { data -> ScoredShot in
                guard let image = small(data, side: 1800) else { return ScoredShot(faces: []) }
                return (try? FaceScorer.score(image)) ?? ScoredShot(faces: [])
            }
        }.value
    }

    /// Puts a photo on the show's shelf and drops the weakest if the show is
    /// over its allowance.
    /// `worths`: each face's worth, faded for people the show has enough of;
    /// the crop follows these.
    private func keep(_ data: Data, shot: ScoredShot, laugh: Int, stars: [Int]?, worths: [Double]) {
        guard var show = record else { return }
        let stamp = DateFormatter()
        stamp.dateFormat = "HHmmss-SSS"
        var boxes = shot.faces.map(FaceBox.init)
        for i in boxes.indices where i < worths.count { boxes[i].worth = worths[i] }
        let photo = PhotoRecord(id: stamp.string(from: Date()), laugh: laugh, taken: Date(), score: shot.score,
                                laughing: shot.laughing, faces: boxes, stars: stars)
        do {
            try store.write(data, for: photo, in: show)
        } catch {
            note = "Phone storage: \(error.localizedDescription)"
            return
        }
        show.photos.append(photo)
        let extra = Budget.over(show.photos, limit: photoLimit)
        if !extra.isEmpty {
            store.erase(extra, in: show)
            show.photos.removeAll { extra.contains($0.id) }
            store.log(show, "pruned", ["ids": extra])
        }
        show.laughs = laughs
        record = show
        store.save(show)
        kept = show.photos.count
    }

    /// Keeps the battery reading on the screen fresh between health notes.
    private func watchBattery() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        guard batteryWatch.isEmpty else { return }
        for name in [UIDevice.batteryLevelDidChangeNotification, UIDevice.batteryStateDidChangeNotification] {
            batteryWatch.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.readBattery() }
            })
        }
    }

    private func readBattery() {
        let value = Double(UIDevice.current.batteryLevel)
        if value >= 0 { battery = value }
        let state = UIDevice.current.batteryState
        charging = state == .charging || state == .full
    }

    private func readHealth() {
        readBattery()
        let state = ProcessInfo.processInfo.thermalState
        hot = state == .serious || state == .critical
        if let show = record { store.log(show, "health", ["battery": battery, "thermal": state.rawValue, "line": line]) }
    }

    /// A smaller copy with the photo's rotation applied.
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
