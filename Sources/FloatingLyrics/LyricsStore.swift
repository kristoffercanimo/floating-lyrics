import Foundation

/// Keeps looked-up lyrics on disk (~/Library/Caches/FloatingLyrics) so replays need no network.
/// "Not found" results are kept for a week, then looked up again in case LRCLIB gained them.
final class LyricsStore {
    private struct Entry: Codable {
        let lyrics: Lyrics
        let savedAt: Date
    }

    private let dir: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("FloatingLyrics", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
    private var memory: [String: Lyrics] = [:]
    private let notFoundTTL: TimeInterval = 7 * 24 * 3600

    private func file(_ id: String) -> URL {
        let safe = id.map { $0.isLetter || $0.isNumber ? $0 : "_" }
        return dir.appendingPathComponent(String(safe) + ".json")
    }

    func get(_ id: String) -> Lyrics? {
        if let l = memory[id] { return l }
        guard let data = try? Data(contentsOf: file(id)),
              let e = try? JSONDecoder().decode(Entry.self, from: data) else { return nil }
        if e.lyrics == .notFound && Date().timeIntervalSince(e.savedAt) > notFoundTTL { return nil }
        memory[id] = e.lyrics
        return e.lyrics
    }

    func put(_ id: String, _ lyrics: Lyrics) {
        memory[id] = lyrics
        if let data = try? JSONEncoder().encode(Entry(lyrics: lyrics, savedAt: Date())) {
            try? data.write(to: file(id), options: .atomic)
        }
    }
}
