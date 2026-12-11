import AVFoundation
import CoreImage
import CrowdCore
import Foundation
import SoundAnalysis

// crowdlab: runs the phone's logic on the Mac over real material.
//   crowdlab listen <audio file> [--window 1.0] [--overlap 0.75] [--csv out.csv]
//   crowdlab faces <image>...

final class Collector: NSObject, SNResultsObserving {
    var rows: [RoomSound] = []
    var failure: Error?
    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let r = result as? SNClassificationResult else { return }
        var table: [String: Double] = [:]
        for c in r.classifications { table[c.identifier] = c.confidence }
        rows.append(RoomSound(time: r.timeRange.start.seconds, confidences: table))
    }
    func request(_ request: SNRequest, didFailWithError error: Error) { failure = error }
}

func value(_ flag: String, in args: [String]) -> String? {
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    return args[i + 1]
}

func listen(_ args: [String]) throws {
    guard let path = args.first else { throw LabError.usage("listen <audio file>") }
    let window = Double(value("--window", in: args) ?? "") ?? ListenSettings.windowSeconds
    let overlap = Double(value("--overlap", in: args) ?? "") ?? ListenSettings.overlap
    let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
    request.windowDuration = CMTime(seconds: window, preferredTimescale: 48_000)
    request.overlapFactor = overlap
    let analyzer = try SNAudioFileAnalyzer(url: URL(fileURLWithPath: path))
    let collector = Collector()
    try analyzer.add(request, withObserver: collector)
    analyzer.analyze()
    if let failure = collector.failure { throw failure }

    if let csv = value("--csv", in: args) {
        let lines = ["time,laugh,cheer,speech"] + collector.rows.map {
            String(format: "%.2f,%.3f,%.3f,%.3f", $0.time, $0.laugh, $0.cheer, $0.speech)
        }
        try lines.joined(separator: "\n").write(toFile: csv, atomically: true, encoding: .utf8)
    }

    var trigger = LaughTrigger()
    var laughs: [(start: Double, end: Double, peak: Double)] = []
    var open: (start: Double, peak: Double)?
    for row in collector.rows {
        for event in trigger.feed(row) {
            switch event {
            case .started(let t): open = (t, row.reaction)
            case .ended(let t):
                if let o = open { laughs.append((o.start, t, o.peak)) }
                open = nil
            }
        }
        if open != nil { open!.peak = max(open!.peak, row.reaction) }
    }
    if let o = open, let last = collector.rows.last { laughs.append((o.start, last.time, o.peak)) }

    let length = collector.rows.last?.time ?? 0
    print(String(format: "%d readings over %.0f s, %d laughs", collector.rows.count, length, laughs.count))
    for l in laughs {
        print(String(format: "%7.1f  %@  %4.1f s  peak %.2f", l.start, clock(l.start), l.end - l.start, l.peak))
    }
}

func clock(_ t: Double) -> String { String(format: "%02d:%02d", Int(t) / 60, Int(t) % 60) }

func faces(_ args: [String]) throws {
    guard !args.isEmpty else { throw LabError.usage("faces <image>...") }
    for path in args {
        let url = URL(fileURLWithPath: path)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            print("\(url.lastPathComponent): cannot read"); continue
        }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let raw = (props?[kCGImagePropertyOrientation] as? UInt32) ?? 1
        let orientation = CGImagePropertyOrientation(rawValue: raw) ?? .up
        let started = Date()
        let shot = try FaceScorer.score(image, orientation: orientation)
        let ms = Date().timeIntervalSince(started) * 1000
        print(String(format: "%@  score %.2f  faces %d  laughing %d  (%.0f ms)",
                     url.lastPathComponent, shot.score, shot.faces.count, shot.laughing, ms))
        if args.contains("--detail") {
            for f in shot.faces.sorted(by: { $0.worth > $1.worth }).prefix(8) {
                print(String(format: "    size %.3f  open %.2f  smile %.2f  quality %.2f  laugh %.2f  worth %.3f",
                             f.size, f.mouthOpen, f.smile, f.quality, f.laugh, f.worth))
            }
        }
    }
}

func look(_ args: [String]) throws {
    guard let path = args.first, let out = value("--out", in: args) else { throw LabError.usage("look <photo> --out <file> [--preset club] [--strength 0.7] [--nocrop]") }
    let data = try Data(contentsOf: URL(fileURLWithPath: path))
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, [
              kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
              kCGImageSourceThumbnailMaxPixelSize: 1800] as CFDictionary) else { throw LabError.usage("cannot read photo") }
    let shot = try FaceScorer.score(thumb)
    var show = ShowRecord(id: "lab", started: Date())
    show.place = "ROBIN's"; show.latitude = 47.3769; show.longitude = 8.5417
    show.look = Look(preset: Look.Preset(rawValue: value("--preset", in: args) ?? "club") ?? .club,
                     strength: Double(value("--strength", in: args) ?? "") ?? 0.7,
                     crop: !args.contains("--nocrop"))
    let photo = PhotoRecord(id: "lab", laugh: 7, taken: Date(), score: shot.score, laughing: shot.laughing,
                            faces: shot.faces.map(FaceBox.init))
    guard let jpeg = LookEngine.export(data, photo: photo, show: show) else { throw LabError.usage("export failed") }
    try jpeg.write(to: URL(fileURLWithPath: out))
    let level = CIImage(data: data, options: [.applyOrientationProperty: true]).flatMap { LookEngine.faceBrightness($0, faces: photo.faces) }
    let cut = LookEngine.cropRect(faces: photo.faces).map { "\($0)" } ?? "none"
    print("\(out): \(photo.faces.count) faces, face brightness \(((level ?? -1) * 100).rounded() / 100), crop \(cut)")
}

func auto(_ args: [String]) throws {
    guard let path = args.first else { throw LabError.usage("auto <csv from listen>") }
    let rows = try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n").dropFirst().map { line -> RoomSound in
        let f = line.split(separator: ",").map { Double($0)! }
        return RoomSound(time: f[0], laugh: f[1] * (Double(value("--scale", in: args) ?? "") ?? 1), cheer: f[2], speech: f[3])
    }
    var level = AutoLevel(), trigger = LaughTrigger(), fixed = LaughTrigger()
    var autoCount = 0, fixedCount = 0, lines: [String] = [], next = 0.0
    for row in rows {
        trigger.on = level.feed(row)
        for case .started in trigger.feed(row) { autoCount += 1 }
        for case .started in fixed.feed(row) { fixedCount += 1 }
        if row.time >= next { lines.append("\(clock(row.time)) \((trigger.on * 100).rounded() / 100)"); next += 300 }
    }
    print("fixed line: \(fixedCount) laughs, auto: \(autoCount) laughs")
    print("line every 5 min: " + lines.joined(separator: "  "))
}

enum LabError: Error { case usage(String) }

let arguments = Array(CommandLine.arguments.dropFirst())
do {
    switch arguments.first {
    case "listen": try listen(Array(arguments.dropFirst()))
    case "faces": try faces(Array(arguments.dropFirst()))
    case "look": try look(Array(arguments.dropFirst()))
    case "auto": try auto(Array(arguments.dropFirst()))
    default: throw LabError.usage("listen <audio file> | faces <image>...")
    }
} catch LabError.usage(let text) {
    FileHandle.standardError.write("usage: crowdlab \(text)\n".data(using: .utf8)!)
    exit(2)
} catch {
    FileHandle.standardError.write("crowdlab: \(error)\n".data(using: .utf8)!)
    exit(1)
}
