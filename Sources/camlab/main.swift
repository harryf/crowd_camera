import AVFoundation
import CoreImage
import CamCore
import Foundation
import SoundAnalysis

// camlab: runs the phone's logic on the Mac over real material.
//   camlab listen <audio file> [--window 1.0] [--overlap 0.75] [--csv out.csv]
//   camlab faces <image>...

final class Collector: NSObject, SNResultsObserving {
    var rows: [RoomSound] = []
    /// The two strongest labels of each reading, for looking at what else is in the room.
    var tops: [String] = []
    var failure: Error?
    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let r = result as? SNClassificationResult else { return }
        var table: [String: Double] = [:]
        for c in r.classifications { table[c.identifier] = c.confidence }
        rows.append(RoomSound(time: r.timeRange.start.seconds, confidences: table))
        tops.append(r.classifications.prefix(3).map { "\($0.identifier):\(Int(($0.confidence * 100).rounded()))" }.joined(separator: " "))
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
        let lines = ["time,laugh,cheer,speech,music,top"] + zip(collector.rows, collector.tops).map { row, top in
            String(format: "%.2f,%.3f,%.3f,%.3f,%.3f,", row.time, row.laugh, row.cheer, row.speech, row.music) + top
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
                            faces: shot.faces.map(FaceBox.init), position: 1,
                            tilt: Double(value("--tilt", in: args) ?? ""))
    guard let jpeg = LookEngine.export(data, photo: photo, show: show) else { throw LabError.usage("export failed") }
    try jpeg.write(to: URL(fileURLWithPath: out))
    let level = CIImage(data: data, options: [.applyOrientationProperty: true]).flatMap { LookEngine.faceBrightness($0, faces: photo.faces) }
    let cut = LookEngine.cropRect(faces: photo.faces).map { "\($0)" } ?? "none"
    print("\(out): \(photo.faces.count) faces, face brightness \(((level ?? -1) * 100).rounded() / 100), crop \(cut)")
}

func auto(_ args: [String]) throws {
    guard let path = args.first else { throw LabError.usage("auto <csv from listen>") }
    let scale = Double(value("--scale", in: args) ?? "") ?? 1
    let rows = try readings(path).map { row -> RoomSound in
        var row = row
        row.laugh *= scale
        return row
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

/// Reads a csv written by `listen`. Older files have no music column.
func readings(_ path: String) throws -> [RoomSound] {
    try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n").dropFirst().map { line in
        let f = line.split(separator: ",", omittingEmptySubsequences: false)
        func n(_ i: Int) -> Double { i < f.count ? Double(f[i]) ?? 0 : 0 }
        return RoomSound(time: n(0), laugh: n(1), cheer: n(2), speech: n(3), music: n(4))
    }
}

/// Replays the app's listening over csv files: automatic line, music gate.
func replay(_ args: [String]) throws {
    let files = args.filter { $0.hasSuffix(".csv") }
    guard !files.isEmpty else { throw LabError.usage("replay <csv from listen>... [--quiet] [--memory 4] [--music 0.6] [--speech 0.3]") }
    var total = 0, totalBlocked = 0, totalLate = 0, musicSeconds = 0.0, seconds = 0.0
    for path in files {
        let rows = try readings(path)
        var gate = MusicGate(memory: Double(value("--memory", in: args) ?? "") ?? 8,
                             musicOn: Double(value("--music", in: args) ?? "") ?? 0.7,
                             speechOn: Double(value("--speech", in: args) ?? "") ?? 0.2,
                             talk: Double(value("--talk", in: args) ?? "") ?? 0.45,
                             longestHold: Double(value("--hold", in: args) ?? "") ?? 20)
        var level = AutoLevel(), open = LaughTrigger(), gated = LaughTrigger()
        var laughs = 0, blocked: [String] = [], gatedLaughs = 0, before = 0.0, late = 0
        for row in rows {
            let playing = gate.feed(row)
            if playing { musicSeconds += row.time - before }
            before = row.time
            // As in the app: music does not teach the line.
            let line = playing ? level.line : level.feed(row)
            open.on = line; gated.on = line
            for case .started in open.feed(row) {
                laughs += 1
                if playing { blocked.append(clock(row.time)); if row.time > 120 { late += 1 } }
            }
            for case .started in gated.feed(row, blocked: playing) { gatedLaughs += 1 }
        }
        seconds += rows.last?.time ?? 0
        total += laughs; totalBlocked += laughs - gatedLaughs; totalLate += late
        if !args.contains("--quiet") || laughs != gatedLaughs {
            let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            var seen = Set<String>()
            let at = blocked.filter { seen.insert($0).inserted }.prefix(12).joined(separator: " ")
            print("\(name): \(laughs) laughs, \(gatedLaughs) with the music gate" + (at.isEmpty ? "" : "  held back at \(at)"))
        }
    }
    print("\(files.count) files, \(Int(seconds / 60)) min: \(total) laughs, \(total - totalBlocked) with the music gate (\(totalBlocked) held back, about \(totalLate) of them after the first two minutes); music or its tail for \(Int(musicSeconds)) s")
}

/// Comedian mode on photos of a stage: who is found, what the photo is worth
/// as a close and as a wide picture, and with --out the two cuts as files.
func stage(_ args: [String]) throws {
    let out = value("--out", in: args)
    let paths = args.enumerated().filter {
        !$0.element.hasPrefix("--") && ($0.offset == 0 || !["--out", "--mark"].contains(args[$0.offset - 1]))
    }.map(\.element)
    guard !paths.isEmpty else { throw LabError.usage("stage <image>... [--out <folder>] [--mark x,y]") }
    // The place a tap would mark, 0 to 1 from the top left.
    var mark = Stage.middle
    if let given = value("--mark", in: args)?.split(separator: ",").compactMap({ Double($0) }), given.count == 2 {
        mark = Stage(x: given[0], y: given[1], zoom: 1)
    }
    if let out { try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true) }
    func two(_ x: Double) -> String { "\((x * 100).rounded() / 100)" }
    for path in paths {
        let url = URL(fileURLWithPath: path)
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 6000]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            print("\(url.lastPathComponent): cannot read"); continue
        }
        let started = Date()
        let shot = try StageScorer.score(image, mark: mark)
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        let name = url.deletingPathExtension().lastPathComponent
        print("\(name)  \(image.width)x\(image.height)  body \(shot.body == nil ? "no" : "yes")  face \(shot.face == nil ? "no" : "yes")  quality \(two(shot.faceQuality))  turned \(two(shot.turned))  mouth \(two(shot.mouthOpen))  energy \(two(shot.energy))  close \(two(shot.closeScore)) (\(Int(shot.closePixels)) px)  wide \(two(shot.wideScore))\(shot.whole ? "" : " cut off")  (\(ms) ms)")
        guard let out else { continue }
        let whole = CIImage(cgImage: image)
        if let body = shot.body, let wear = Wear.read(whole, body: body, context: LookEngine.context) {
            print("    wear " + wear.bins.map { "\(Int(($0 * 100).rounded()))" }.joined(separator: " "))
        }
        for cut in Cut.allCases {
            guard let frame = shot.frame(cut) else { continue }
            let e = whole.extent
            let rect = CGRect(x: frame.minX * e.width, y: (1 - frame.maxY) * e.height,
                              width: frame.width * e.width, height: frame.height * e.height).integral
            guard let cg = LookEngine.context.createCGImage(whole.cropped(to: rect), from: rect) else { continue }
            let file = URL(fileURLWithPath: out).appendingPathComponent("\(name)_\(cut.rawValue).jpg")
            guard let destination = CGImageDestinationCreateWithURL(file as CFURL, "public.jpeg" as CFString, 1, nil) else { continue }
            CGImageDestinationAddImage(destination, cg, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
            CGImageDestinationFinalize(destination)
        }
    }
}

enum LabError: Error { case usage(String) }

let arguments = Array(CommandLine.arguments.dropFirst())
do {
    switch arguments.first {
    case "listen": try listen(Array(arguments.dropFirst()))
    case "faces": try faces(Array(arguments.dropFirst()))
    case "look": try look(Array(arguments.dropFirst()))
    case "auto": try auto(Array(arguments.dropFirst()))
    case "replay": try replay(Array(arguments.dropFirst()))
    case "stage": try stage(Array(arguments.dropFirst()))
    default: throw LabError.usage("listen <audio> | replay <csv>... | auto <csv> | faces <image>... | look <photo> --out <file> | stage <image>... [--out <folder>] [--mark x,y]")
    }
} catch LabError.usage(let text) {
    FileHandle.standardError.write("usage: camlab \(text)\n".data(using: .utf8)!)
    exit(2)
} catch {
    FileHandle.standardError.write("camlab: \(error)\n".data(using: .utf8)!)
    exit(1)
}
