import Foundation

/// A run without hands, for checks from the Mac: launch the app with
/// `-selftest` and it starts a show, stops it a few seconds in and prints how
/// long the screen stood still. The console of `devicectl ... launch
/// --console` shows the lines.
@MainActor
enum SelfTest {
    static var wanted: Bool { CommandLine.arguments.contains("-selftest") }

    static func run(_ show: Show) async {
        let dog = Watchdog()
        dog.start()
        try? await Task.sleep(for: .seconds(1))
        // `-selftest comedian` runs the other mode; the setting is put back.
        let usual = show.mode
        if CommandLine.arguments.contains("comedian") { show.mode = .comedian }
        say("start, \(show.mode.rawValue) mode")
        Task { await show.start(wait: 0) }
        try? await Task.sleep(for: .seconds(4))
        say("4 s in: phase \(show.phase), note '\(show.note)', longest stall \(dog.take()) ms")
        say("motion: \(show.motionWord)")
        say("stage: \(show.sightWord)")
        let before = Date()
        await show.stop()
        say("stop returned after \(Int(Date().timeIntervalSince(before) * 1000)) ms, phase \(show.phase)")
        try? await Task.sleep(for: .seconds(2))
        say("2 s after stop: longest stall \(dog.take()) ms")
        try? await Task.sleep(for: .seconds(12))
        say("14 s after stop: longest stall \(dog.take()) ms, phase \(show.phase)")
        show.mode = usual
        say("done")
        exit(0)
    }

    private static func say(_ text: String) {
        print("selftest: \(text)")
        fflush(stdout)
    }
}

/// Measures how long the main thread fails to answer.
final class Watchdog: @unchecked Sendable {
    private let lock = NSLock()
    private var worst = 0.0
    private var asked: Date?

    func start() {
        let thread = Thread { [self] in
            while true {
                lock.lock()
                // Still waiting for the last answer: count the wait so far.
                if let asked { worst = max(worst, Date().timeIntervalSince(asked)) }
                let free = asked == nil
                if free { asked = Date() }
                lock.unlock()
                if free {
                    DispatchQueue.main.async { [self] in
                        lock.lock()
                        if let asked { worst = max(worst, Date().timeIntervalSince(asked)) }
                        asked = nil
                        lock.unlock()
                    }
                }
                Thread.sleep(forTimeInterval: 0.02)
            }
        }
        thread.start()
    }

    /// The longest stall since the last call, in milliseconds.
    func take() -> Int {
        lock.lock()
        defer { lock.unlock() }
        let value = worst
        worst = 0
        return Int(value * 1000)
    }
}
