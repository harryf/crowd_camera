import AVFoundation
import SoundAnalysis

/// Listens to the room and reports a reading about four times a second.
/// Can also keep the show's sound as a small file, for tuning afterwards.
/// Its state is touched on its own queue only.
final class Listener: NSObject, SNResultsObserving, @unchecked Sendable {
    private let engine = AVAudioEngine()
    private var analyzer: SNAudioStreamAnalyzer?
    private var file: AVAudioFile?
    private let queue = DispatchQueue(label: "crowdcamera.listen")
    private var onSound: ((RoomSound) -> Void)?
    private var onFailure: ((String) -> Void)?

    static func allowed() async -> Bool {
        await withCheckedContinuation { done in
            AVAudioApplication.requestRecordPermission { done.resume(returning: $0) }
        }
    }

    /// `record`: where to keep the sound, or nil for no recording.
    /// Start and stop both run on the listener's own queue, in the order
    /// they were asked for, so the screen never waits for the microphone.
    func start(record: URL?, onSound: @escaping (RoomSound) -> Void, onFailure: @escaping (String) -> Void) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try self.begin(record: record, onSound: onSound, onFailure: onFailure)
                    done.resume()
                } catch {
                    done.resume(throwing: error)
                }
            }
        }
    }

    private func begin(record: URL?, onSound: @escaping (RoomSound) -> Void, onFailure: @escaping (String) -> Void) throws {
        self.onSound = onSound
        self.onFailure = onFailure

        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.record, mode: .measurement, options: [])
        try audio.setActive(true)

        let format = engine.inputNode.outputFormat(forBus: 0)
        let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
        request.windowDuration = CMTime(seconds: ListenSettings.windowSeconds, preferredTimescale: 48_000)
        request.overlapFactor = ListenSettings.overlap
        let analyzer = SNAudioStreamAnalyzer(format: format)
        try analyzer.add(request, withObserver: self)
        self.analyzer = analyzer

        if let record {
            file = try? AVAudioFile(forWriting: record, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: format.sampleRate,
                AVNumberOfChannelsKey: format.channelCount,
                AVEncoderBitRateKey: 48_000,
            ])
        }

        engine.inputNode.removeTap(onBus: 0)
        engine.inputNode.installTap(onBus: 0, bufferSize: 8192, format: format) { [weak self] buffer, when in
            self?.queue.async {
                self?.analyzer?.analyze(buffer, atAudioFramePosition: when.sampleTime)
                try? self?.file?.write(from: buffer)
            }
        }
        engine.prepare()
        try engine.start()

        NotificationCenter.default.addObserver(self, selector: #selector(interrupted(_:)),
                                               name: AVAudioSession.interruptionNotification, object: audio)
    }

    /// Returns at once; the microphone is let go in the background.
    func stop() {
        queue.async {
            NotificationCenter.default.removeObserver(self)
            self.onSound = nil
            self.engine.inputNode.removeTap(onBus: 0)
            self.engine.stop()
            self.analyzer?.completeAnalysis()
            self.analyzer = nil
            self.file = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    /// A phone call or an alarm takes the microphone; take it back after.
    @objc private func interrupted(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
        queue.async {
            guard self.analyzer != nil else { return }
            do {
                try AVAudioSession.sharedInstance().setActive(true)
                try self.engine.start()
            } catch {
                self.onFailure?("Microphone lost: \(error.localizedDescription)")
            }
        }
    }

    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let result = result as? SNClassificationResult else { return }
        var table: [String: Double] = [:]
        for name in RoomSound.laughClasses + RoomSound.cheerClasses + RoomSound.musicClasses + ["speech"] {
            table[name] = result.classification(forIdentifier: name)?.confidence
        }
        onSound?(RoomSound(time: result.timeRange.start.seconds, confidences: table))
    }

    func request(_ request: SNRequest, didFailWithError error: Error) {
        onFailure?("Listening stopped: \(error.localizedDescription)")
    }
}
