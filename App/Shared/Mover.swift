import CoreMotion
import Foundation

/// Reads the phone's motion sensors (gyroscope and accelerometer, fused by
/// Core Motion) twenty times a second. No compass and no permission in this.
final class Mover: @unchecked Sendable {
    private let manager = CMMotionManager()
    private let queue = OperationQueue()

    init() { queue.maxConcurrentOperationCount = 1 }

    /// False on a device without the sensors; the app then works as before.
    @discardableResult
    func start(_ onSample: @escaping @Sendable (MotionSample) -> Void) -> Bool {
        guard manager.isDeviceMotionAvailable else { return false }
        guard !manager.isDeviceMotionActive else { return true }
        manager.deviceMotionUpdateInterval = 0.05
        // A frame that needs no magnet: up is up, the rest is where the
        // phone happened to point when the sensors started.
        manager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: queue) { motion, _ in
            guard let m = motion else { return }
            let r = m.rotationRate, a = m.userAcceleration, g = m.gravity, q = m.attitude.quaternion
            onSample(MotionSample(time: m.timestamp,
                                  turn: (r.x * r.x + r.y * r.y + r.z * r.z).squareRoot(),
                                  push: (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot(),
                                  gx: g.x, gy: g.y, gz: g.z,
                                  facing: Facing(x: q.x, y: q.y, z: q.z, w: q.w)))
        }
        return true
    }

    func stop() { manager.stopDeviceMotionUpdates() }
}
