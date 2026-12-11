import CoreGraphics
import Foundation
import ImageIO
import Vision

/// One face in a photo and how much it is worth to an ad.
public struct ScoredFace: Sendable {
    /// Face height as a fraction of the photo's height.
    public var size: Double
    /// Mouth opening: inner lip height over mouth width. A closed mouth is near 0.
    public var mouthOpen: Double
    /// Mouth width over face width. A broad grin is wide.
    public var smile: Double
    /// Apple's face capture quality (sharp, lit, facing the lens), 0 to 1.
    public var quality: Double
    /// Box in the photo, 0 to 1, origin top left.
    public var box: CGRect

    /// 0 to 1: how much this face looks like it is laughing.
    public var laugh: Double {
        let open = FaceScorer.ramp(mouthOpen, from: FaceScorer.openFrom, to: FaceScorer.openTo)
        let wide = FaceScorer.ramp(smile, from: FaceScorer.smileFrom, to: FaceScorer.smileTo)
        return min(1, open * 0.65 + wide * 0.35 + open * wide * 0.3)
    }

    /// Laugh, weighted by how big and how clean the face is.
    public var worth: Double {
        let big = FaceScorer.ramp(size, from: 0.03, to: 0.25)
        return laugh * (0.35 + 0.65 * big) * (0.5 + 0.5 * quality)
    }
}

/// A whole photo's verdict.
public struct ScoredShot: Sendable {
    public var faces: [ScoredFace]

    public init(faces: [ScoredFace]) { self.faces = faces }

    /// Faces that read as laughing.
    public var laughing: Int { faces.filter { $0.laugh >= 0.5 }.count }

    /// The best faces carry the photo; a crowd behind them adds a little.
    public var score: Double {
        let ranked = faces.map(\.worth).sorted(by: >)
        var total = 0.0
        for (i, w) in ranked.prefix(6).enumerated() { total += w / Double(i + 1) }
        return total
    }
}

public enum FaceScorer {
    // Ramps set from the gallery photos, see ISA Decisions.
    static let openFrom = 0.08, openTo = 0.45
    static let smileFrom = 0.28, smileTo = 0.45

    static func ramp(_ x: Double, from: Double, to: Double) -> Double {
        guard to > from else { return 0 }
        return min(1, max(0, (x - from) / (to - from)))
    }

    public static func score(_ image: CGImage, orientation: CGImagePropertyOrientation = .up) throws -> ScoredShot {
        let landmarks = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(cgImage: image, orientation: orientation)
        try handler.perform([landmarks])
        let found = landmarks.results ?? []
        guard !found.isEmpty else { return ScoredShot(faces: []) }

        let quality = VNDetectFaceCaptureQualityRequest()
        quality.inputFaceObservations = found
        try? handler.perform([quality])
        var qualityByID: [UUID: Double] = [:]
        for q in quality.results ?? [] { qualityByID[q.uuid] = Double(q.faceCaptureQuality ?? 0) }

        return ScoredShot(faces: found.map { face in
            let box = face.boundingBox
            let mouth = mouthShape(face)
            return ScoredFace(
                size: Double(box.height),
                mouthOpen: mouth.open,
                smile: mouth.wide,
                quality: qualityByID[face.uuid] ?? 0,
                box: CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height))
        })
    }

    /// Lip landmarks come in the face box's own 0 to 1 space, so widths and
    /// heights there are already relative to the face.
    static func mouthShape(_ face: VNFaceObservation) -> (open: Double, wide: Double) {
        guard let marks = face.landmarks,
              let inner = marks.innerLips?.normalizedPoints, inner.count >= 4,
              let outer = marks.outerLips?.normalizedPoints, outer.count >= 4 else { return (0, 0) }
        // The box is not square in photo pixels when the photo is not, but
        // Vision's face boxes are square in pixels, so the two axes compare.
        let roll = CGFloat(truncating: face.roll ?? 0)
        func level(_ points: [CGPoint]) -> [CGPoint] {
            let c = cos(-roll), s = sin(-roll)
            return points.map { CGPoint(x: $0.x * c - $0.y * s, y: $0.x * s + $0.y * c) }
        }
        let i = level(inner), o = level(outer)
        let innerHeight = (i.map(\.y).max()! - i.map(\.y).min()!)
        let outerWidth = (o.map(\.x).max()! - o.map(\.x).min()!)
        guard outerWidth > 0 else { return (0, 0) }
        return (Double(innerHeight / outerWidth), Double(outerWidth))
    }
}
