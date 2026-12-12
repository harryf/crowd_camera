import CoreImage
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// Appends lines to a file off the main thread: the sound readings and
/// the looks at the stage come several times a second.
final class Tape: @unchecked Sendable {
    private let queue = DispatchQueue(label: "comedycam.tape", qos: .utility)
    private var handle: FileHandle?

    init(_ url: URL, header: String? = nil) {
        let fresh = !FileManager.default.fileExists(atPath: url.path)
        if fresh { FileManager.default.createFile(atPath: url.path, contents: nil) }
        handle = try? FileHandle(forWritingTo: url)
        _ = try? handle?.seekToEnd()
        if fresh, let header { write(header) }
    }

    func write(_ line: String) {
        queue.async { self.handle?.write(Data((line + "\n").utf8)) }
    }

    func close() {
        queue.async {
            try? self.handle?.close()
            self.handle = nil
        }
    }
}

/// Small copies of pictures in a show's `frames` folder, for the lab: one
/// of the room every few seconds, and one of every shot of a burst, kept
/// or not. They never leave the phone unless the learning data is sent.
final class Stills: @unchecked Sendable {
    let folder: URL
    private let context = CIContext(options: [.cacheIntermediates: false])

    init(folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    static func stamp(_ date: Date) -> String {
        let format = DateFormatter()
        format.dateFormat = "HHmmss"
        return format.string(from: date)
    }

    /// The room as the camera sees it now. Called on the camera's frame thread.
    func keep(_ pixels: CVPixelBuffer, _ orientation: CGImagePropertyOrientation) {
        let image = CIImage(cvPixelBuffer: pixels).oriented(orientation)
        let scale = Study.stillSide / max(1, max(image.extent.width, image.extent.height))
        let small = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let data = context.jpegRepresentation(of: small, colorSpace: space,
                                                    options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.5])
        else { return }
        try? data.write(to: folder.appendingPathComponent("w-\(Self.stamp(Date())).jpg"))
    }

    /// Every shot of a burst as `<name>-<index>.jpg`. Off the main thread.
    func keep(burst photos: [Data], named name: String) {
        for (index, photo) in photos.enumerated() {
            guard let image = Shot.small(photo, side: Study.shotSide) else { continue }
            let data = NSMutableData()
            guard let out = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { continue }
            CGImageDestinationAddImage(out, image, [kCGImageDestinationLossyCompressionQuality: 0.6] as CFDictionary)
            guard CGImageDestinationFinalize(out) else { continue }
            try? (data as Data).write(to: folder.appendingPathComponent("\(name)-\(index).jpg"))
        }
    }
}

/// What the phone and the app are, for the first line of a show's notes.
enum Build {
    static var facts: [String: Any] {
        var system = utsname()
        uname(&system)
        let model = withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return ["version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
                "build": Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
                "phone": model, "ios": UIDevice.current.systemVersion]
    }
}
