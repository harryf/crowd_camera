import Foundation

/// The wait between the tap on Start and the show beginning, so the phone
/// can be put in its place first.
public enum Countdown {
    public static let usual = 10
    public static let longest = 60
    /// The show begins before the count is over once the phone has stood
    /// still for this many seconds.
    public static let settle = 3.0

    /// A wait the app accepts: 0 (none) to `longest` seconds.
    public static func clamp(_ seconds: Int) -> Int { min(max(seconds, 0), longest) }

    /// Whole seconds still to show: 10 right after the tap, 1 during the
    /// last second, 0 when the show should begin.
    public static func left(until end: Date, now: Date) -> Int {
        max(0, Int(end.timeIntervalSince(now).rounded(.up)))
    }
}
