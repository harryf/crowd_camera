import CoreGraphics
import Foundation

/// Works out how far to zoom in so the crowd fills the picture.
public enum Framing {
    /// `faces`: boxes seen while sampling, 0 to 1 in the frame, any origin.
    /// Returns a zoom multiplier of 1 (stay) up to `most`. Zoom is about the
    /// centre of the frame, so the face furthest from the centre sets it.
    public static func zoom(for faces: [CGRect], most: Double = 2.5, margin: Double = 0.12) -> Double {
        guard faces.count >= 2 else { return 1 }
        var reach = 0.0
        for box in faces {
            reach = max(reach, abs(Double(box.minX) - 0.5), abs(Double(box.maxX) - 0.5),
                        abs(Double(box.minY) - 0.5), abs(Double(box.maxY) - 0.5))
        }
        let needed = reach + margin
        guard needed > 0, needed < 0.5 else { return 1 }
        return min(most, max(1, 0.5 / needed))
    }
}
