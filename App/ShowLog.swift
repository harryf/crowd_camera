import Foundation

/// One folder per show in the app's Documents (visible in the Files app):
/// a line per event in log.jsonl, and the show's sound beside it.
final class ShowLog {
    let folder: URL
    private let handle: FileHandle?
    private let started = Date()

    init() {
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd_HHmm"
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        folder = documents.appendingPathComponent(stamp.string(from: started), isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("log.jsonl")
        FileManager.default.createFile(atPath: file.path, contents: nil)
        handle = try? FileHandle(forWritingTo: file)
    }

    var soundFile: URL { folder.appendingPathComponent("room.m4a") }

    func write(_ kind: String, _ fields: [String: Any] = [:]) {
        var line = fields
        line["kind"] = kind
        line["t"] = (Date().timeIntervalSince(started) * 10).rounded() / 10
        line["at"] = ISO8601DateFormatter().string(from: Date())
        guard let data = try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys]) else { return }
        handle?.write(data)
        handle?.write(Data("\n".utf8))
    }

    func close() { try? handle?.close() }
}
