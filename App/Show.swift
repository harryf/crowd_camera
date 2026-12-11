import CoreLocation
import ImageIO
import SwiftUI
import UIKit

/// Runs a show: learns the room, hears a laugh, takes a burst, keeps the best.
@MainActor
final class Show: ObservableObject {
    enum Phase { case idle, countdown, framing, running, paused, stopping }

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
    /// The show's name from the calendar, while it runs.
    @Published var showTitle = ""
    @Published var hot = false
    @Published var note = ""
    @Published var zoomNow = 1.0
    /// Set when a show stops, so the screen can open its photos.
    @Published var finished: String?
    /// Seconds left before the show begins, while the phone is being placed.
    @Published var count = 0
    /// The phone was knocked or picked up and has not come to rest yet: no
    /// photos meanwhile.
    @Published var moving = false

    @AppStorage("sensitivity") var sensitivity: Sensitivity = .auto
    /// 0 means work it out from the faces.
    @AppStorage("zoom") var zoom = 0.0
    @AppStorage("keepPerLaugh") var keepPerLaugh = 2
    @AppStorage("photoLimit") var photoLimit = 150
    @AppStorage("recordSound") var recordSound = true
    /// Off unless asked for: the photos leave by the share sheet, and a copy
    /// in Photos is one more thing to clean up.
    @AppStorage("saveToPhotos") var saveToPhotos = false
    /// Seconds between the tap on Start and the show beginning. 0 for none.
    @AppStorage("countdown") var countdown = Countdown.usual

    let camera = Camera()
    let store: ShowStore
    let diary: Diary
    let zoomStops = Camera.zoomStops()
    private let listener = Listener()
    private let locator = Locator()
    private var trigger = LaughTrigger()
    private var auto = AutoLevel()
    private var gate = MusicGate()
    private var seats = Seats()
    private let mover = Mover()
    private var steady = Steady()
    /// Which place the phone stands in, counted per show from 1.
    private var position = 1
    /// The phone was moved while the show was paused.
    private var movedInPause = false
    private var lastFelt = Date()
    private var record: ShowRecord?
    private var burst: Task<Void, Never>?
    private var framing: Task<Void, Never>?
    private var batteryWatch: [NSObjectProtocol] = []
    private var healthTimer: Timer?
    private var clockStart = Date()
    /// Photos kept since the last Start.
    private var added = 0
    /// Goes up with every countdown, so a called off one knows it is over.
    private var wave = 0

    /// Shots in one laugh: at least `fewest` even if the laugh is short,
    /// at most `most`, one every `gap`.
    private let fewest = 3
    private var most: Int { hot ? 3 : 6 }
    private let gap: Duration = .milliseconds(280)

    init(store: ShowStore, diary: Diary) { self.store = store; self.diary = diary }

    var active: Bool { phase != .idle }
    /// The show being recorded into; it cannot be deleted meanwhile.
    var current: String? { record?.id }

    // MARK: start, pause, stop

    /// `wait`: seconds to count down first; nil takes the setting.
    func start(wait: Int? = nil) async {
        guard phase == .idle else { return }
        note = ""
        word = ""
        guard await Camera.allowed() else { note = "Camera access is off. Settings, Crowd Camera."; return }
        guard await Listener.allowed() else { note = "Microphone access is off. Settings, Crowd Camera."; return }
        guard phase == .idle else { return }
        steady = Steady()
        moving = false
        mover.start { [weak self] sample in Task { @MainActor in self?.felt(sample) } }
        // Time to put the phone in its place. Nothing is opened and no
        // folder is made until the count is over.
        guard await countDown(Countdown.clamp(wait ?? countdown)) else { return }
        // A show from the calendar goes on in its own folder if it was
        // started before; laughs and seats count on from there.
        let begun = store.begin(diary.show())
        let show = begun.show
        record = show
        laughs = show.laughs; kept = show.photos.count; added = 0
        showTitle = show.title ?? ""
        clockStart = Date()
        auto = AutoLevel()
        gate = MusicGate()
        seats = Seats(first: Seats.next(after: show.photos))
        // A new Start may be a new place: its photos get their own number.
        position = Position.next(after: show.photos)
        trigger = LaughTrigger(on: sensitivity.on)
        line = trigger.on
        guard await open() else {
            if show.photos.isEmpty { store.delete(show) }
            record = nil; showTitle = ""
            mover.stop()
            return
        }

        UIApplication.shared.isIdleTimerDisabled = true
        watchBattery()
        readHealth()
        healthTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.readHealth() }
        }
        store.log(show, "start", ["sensitivity": sensitivity.rawValue, "zoom": zoom, "keep": keepPerLaugh,
                                  "limit": photoLimit, "battery": battery,
                                  "show": show.title ?? "", "carried_on": begun.carriedOn,
                                  "position": position])
        Task { await self.findPlace() }
        frame()
    }

    /// Counts down from the phase it is called in (idle or paused) and comes
    /// back to it. The count is the longest wait: once the phone has stood
    /// still for a few seconds after the tap, the wait is over. False when
    /// Stop called it off meanwhile.
    private func countDown(_ seconds: Int) async -> Bool {
        guard seconds > 0 else { return true }
        wave += 1
        let mine = wave
        let before = phase
        let tapped = Date()
        let end = tapped.addingTimeInterval(Double(seconds))
        phase = .countdown
        UIApplication.shared.isIdleTimerDisabled = true
        while true {
            let left = Countdown.left(until: end, now: Date())
            if left == 0 { break }
            if steady.still >= Countdown.settle, Date().timeIntervalSince(tapped) >= Countdown.settle { break }
            count = left
            try? await Task.sleep(for: .milliseconds(100))
            guard phase == .countdown, wave == mine else { return false }
        }
        count = 0
        phase = before
        return true
    }

    func pause() {
        guard phase == .running || phase == .framing, let show = record else { return }
        close()
        phase = .paused
        movedInPause = false
        store.log(show, "pause", ["battery": battery])
    }

    /// `wait`: seconds to count down first; nil takes the setting.
    func resume(wait: Int? = nil) async {
        guard phase == .paused else { return }
        guard await countDown(Countdown.clamp(wait ?? countdown)), phase == .paused, let show = record else { return }
        // The phone may stand somewhere else now and the room has changed:
        // what was learned before the pause is not trusted. The line starts
        // where it was and is learned again, seats get new numbers, and
        // `frame` below finds the crowd again.
        if sensitivity == .auto { auto = AutoLevel(start: trigger.on) }
        gate = MusicGate()
        seats = Seats(first: Seats.next(after: show.photos))
        if movedInPause { nextPosition() }
        movedInPause = false
        guard await open() else { return }
        store.log(show, "resume", ["battery": battery, "line": trigger.on, "position": position])
        frame()
    }

    func stop() async {
        if phase == .countdown {
            // Nothing is open, so there is nothing to put away. Before a
            // show that is back to the start; after a pause, back to paused.
            count = 0
            if record == nil {
                phase = .idle
                mover.stop()
                moving = false
                UIApplication.shared.isIdleTimerDisabled = false
                word = "Start called off."
            } else {
                phase = .paused
            }
            return
        }
        guard phase != .idle, phase != .stopping, var show = record else { return }
        let wasPaused = phase == .paused
        // The screen answers at once; the last burst may still be judged.
        phase = .stopping
        if !wasPaused { close() }
        await burst?.value
        show = record ?? show
        phase = .idle
        mover.stop()
        moving = false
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
        showTitle = ""
        if show.photos.isEmpty {
            // Nothing to look at, so no folder is left behind.
            word = "Stopped. No photos this time."
            store.delete(show)
        } else if added == 0 {
            word = "Stopped. No new photos."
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

    // MARK: motion

    /// One line for the self-test: are the sensors heard?
    var motionWord: String {
        let tilt = steady.tilt.map { "\(($0 * 10).rounded() / 10)" } ?? "unknown"
        return "\(steady.samples) readings, still for \((steady.still * 10).rounded() / 10) s, tilt \(tilt)"
    }

    private func felt(_ sample: MotionSample) {
        lastFelt = Date()
        guard let event = steady.feed(sample) else { return }
        switch event {
        case .moved:
            moving = true
            if let show = record { store.log(show, "moved", ["turn": sample.turn, "push": sample.push]) }
        case .settled(let newPlace, let degrees, let seconds):
            moving = false
            guard let show = record else { return }
            store.log(show, "settled", ["new_place": newPlace, "degrees": (degrees * 10).rounded() / 10,
                                        "seconds": (seconds * 10).rounded() / 10, "swing": steady.swung])
            guard newPlace else { return }
            if phase == .running || phase == .framing {
                // The crowd is somewhere else in the picture now: old seats
                // are wrong and the zoom may no longer fit.
                nextPosition()
                seats = Seats(first: Seats.next(after: show.photos))
                store.log(show, "new_place", ["position": position])
                frame()
            } else {
                movedInPause = true
            }
        }
    }

    /// A new number for the place the phone stands in, unless the current
    /// one has no photos yet.
    private func nextPosition() {
        if (record?.photos ?? []).contains(where: { $0.position == position }) { position += 1 }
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
        // A moving phone takes smeared photos of the wrong thing. If the
        // sensors fall silent mid-move, the show must not wait for ever.
        if moving, Date().timeIntervalSince(lastFelt) > 3 {
            moving = false
            store.log(show, "motion_lost", [:])
        }
        for event in trigger.feed(sound, blocked: held || moving) {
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
        while phase == .running, !moving, photos.count < most, laughing || photos.count < fewest {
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
                                  "zoom": zoomNow, "battery": battery, "position": position])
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
                                laughing: shot.laughing, faces: boxes, stars: stars, position: position,
                                tilt: steady.tilt.map { ($0 * 10).rounded() / 10 })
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
        added += 1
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
        // The strongest shaking since the last note: what "still" looks
        // like in this room, for setting the lines.
        let shake = steady.takePeaks()
        if let show = record {
            store.log(show, "health", ["battery": battery, "thermal": state.rawValue, "line": line,
                                       "turn": (shake.turn * 1000).rounded() / 1000,
                                       "push": (shake.push * 1000).rounded() / 1000])
        }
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
