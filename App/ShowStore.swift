import Foundation
import UIKit

/// The app's own shelf of shows. Each show is a folder in Documents (visible
/// in the Files app): show.json, photos/, log.jsonl and the room sound.
/// Photos live here first, so weak ones can go without asking; the keepers
/// are copied to the Photos library when the show stops.
@MainActor
final class ShowStore: ObservableObject {
    @Published private(set) var shows: [ShowRecord] = []
    private let root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    private var logs: [String: FileHandle] = [:]
    private let thumbs = NSCache<NSString, UIImage>()

    init() { reload() }

    func reload() {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        shows = folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("show.json")) else { return nil }
            return try? decoder.decode(ShowRecord.self, from: data)
        }.sorted { $0.started > $1.started }
    }

    func folder(_ show: ShowRecord) -> URL { root.appendingPathComponent(show.id, isDirectory: true) }
    func file(_ photo: PhotoRecord, in show: ShowRecord) -> URL {
        folder(show).appendingPathComponent("photos/\(photo.id).heic")
    }

    func newShow() -> ShowRecord {
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd_HHmm"
        let now = Date()
        var id = stamp.string(from: now), n = 2
        while FileManager.default.fileExists(atPath: root.appendingPathComponent(id).path) {
            id = stamp.string(from: now) + "-\(n)"; n += 1
        }
        let show = ShowRecord(id: id, started: now)
        try? FileManager.default.createDirectory(at: folder(show).appendingPathComponent("photos"),
                                                 withIntermediateDirectories: true)
        save(show)
        return show
    }

    func save(_ show: ShowRecord) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        if let data = try? encoder.encode(show) {
            try? data.write(to: folder(show).appendingPathComponent("show.json"), options: .atomic)
        }
        if let index = shows.firstIndex(where: { $0.id == show.id }) { shows[index] = show } else { shows.insert(show, at: 0) }
    }

    func show(_ id: String) -> ShowRecord? { shows.first { $0.id == id } }

    func write(_ data: Data, for photo: PhotoRecord, in show: ShowRecord) throws {
        try data.write(to: file(photo, in: show), options: .atomic)
    }

    /// Deletes photo files; the caller takes them out of the record.
    func erase(_ ids: [String], in show: ShowRecord) {
        for id in ids {
            try? FileManager.default.removeItem(at: folder(show).appendingPathComponent("photos/\(id).heic"))
        }
    }

    func delete(_ show: ShowRecord) {
        try? FileManager.default.removeItem(at: folder(show))
        shows.removeAll { $0.id == show.id }
    }

    /// Megabytes a show takes on the phone.
    func size(_ show: ShowRecord) -> Int {
        let files = FileManager.default.enumerator(at: folder(show), includingPropertiesForKeys: [.fileSizeKey])
        var bytes = 0
        while let url = files?.nextObject() as? URL {
            bytes += (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        }
        return bytes / 1_000_000
    }

    func soundFile(_ show: ShowRecord) -> URL {
        var n = 1
        while FileManager.default.fileExists(atPath: folder(show).appendingPathComponent("room-\(n).m4a").path) { n += 1 }
        return folder(show).appendingPathComponent("room-\(n).m4a")
    }

    /// One line in the show's log.jsonl, for tuning after the night.
    func log(_ show: ShowRecord, _ kind: String, _ fields: [String: Any] = [:]) {
        if logs[show.id] == nil {
            let url = folder(show).appendingPathComponent("log.jsonl")
            if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil) }
            let handle = try? FileHandle(forWritingTo: url)
            _ = try? handle?.seekToEnd()
            logs[show.id] = handle
        }
        var line = fields
        line["kind"] = kind
        line["at"] = ISO8601DateFormatter().string(from: Date())
        guard let data = try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys]) else { return }
        logs[show.id]?.write(data)
        logs[show.id]?.write(Data("\n".utf8))
    }

    func closeLog(_ show: ShowRecord) {
        try? logs[show.id]?.close()
        logs[show.id] = nil
    }

    /// A small finished picture for the grid, cached by photo and look.
    func thumbnail(_ photo: PhotoRecord, in show: ShowRecord, side: Int = 420) async -> UIImage? {
        let look = show.look(for: photo)
        let key = "\(show.id)/\(photo.id)/\(side)/\(look.preset.rawValue)/\(look.strength)/\(look.crop)/\(look.exposure)" as NSString
        if let hit = thumbs.object(forKey: key) { return hit }
        let url = file(photo, in: show)
        let image = await Task.detached(priority: .userInitiated) { Finisher.picture(url, photo: photo, look: look, side: side) }.value
        if let image { thumbs.setObject(image, forKey: key) }
        return image
    }
}

/// Renders a photo with its look at screen size.
enum Finisher {
    static func picture(_ url: URL, photo: PhotoRecord, look: Look, side: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        // Work from a copy big enough that the crop still fills `side`.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side * 2,
        ]
        guard let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let finished = LookEngine.render(CIImage(cgImage: small), faces: photo.faces, iso: nil, look: look)
        guard let cg = LookEngine.context.createCGImage(finished, from: finished.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
