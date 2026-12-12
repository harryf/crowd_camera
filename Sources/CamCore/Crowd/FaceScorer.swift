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

    /// Laughing or grinning along, and big enough to read in an ad.
    public var joining: Bool { laugh >= FaceScorer.joinFrom && size >= 0.04 }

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

    /// Faces that read as laughing along.
    public var laughing: Int { faces.filter(\.joining).count }

    public var score: Double { score(fresh: nil) }

    /// The ads that work show several people laughing together with the room
    /// behind them. So: the four best faces carry the photo, two or more
    /// laughing together lift it, and a frame with hardly anyone in it loses.
    /// `fresh` holds one number per face, 1 or less: how new that person is
    /// to the show's photos (see `Variety`).
    public func score(fresh: [Double]?) -> Double {
        let ranked = worths(fresh: fresh).sorted(by: >)
        var base = 0.0
        for (w, weight) in zip(ranked, Self.weights) { base += w * weight }
        let together = laughing >= 3 ? 1.3 : (laughing == 2 ? 1.15 : 1.0)
        return base * together * Self.crowd[min(faces.count, Self.crowd.count - 1)]
    }

    /// Each face's worth, faded for people the show already has photos of.
    public func worths(fresh: [Double]?) -> [Double] {
        faces.enumerated().map { i, face in face.worth * (fresh.map { i < $0.count ? $0[i] : 1 } ?? 1) }
    }

    /// The faces a crop should be about: up to two, laughing, best first.
    public func stars(fresh: [Double]?) -> [Int] {
        let worth = worths(fresh: fresh)
        return faces.indices.filter { faces[$0].joining }.sorted { worth[$0] > worth[$1] }.prefix(2).map { $0 }
    }

    static let weights = [1.0, 0.8, 0.6, 0.4]
    /// By number of faces in the frame: none, one, two, three, four or more.
    static let crowd = [0.6, 0.7, 0.8, 0.9, 1.0]
}

public enum FaceScorer {
    // Ramps set from the gallery photos, see ISA Decisions.
    static let openFrom = 0.08, openTo = 0.45
    static let smileFrom = 0.28, smileTo = 0.45
    /// Laugh level from which a face counts as laughing along. Set by eye on
    /// eight ad pictures: at 0.5 clear grins on small faces were missed.
    static let joinFrom = 0.3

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
