import Foundation

/// A word start inside a line, from "enhanced" LRC (`<mm:ss.xx>` before each word).
struct WordTime: Equatable, Codable {
    let time: Double  // seconds
    let offset: Int   // character index into the line's text
}

struct LyricLine: Equatable, Codable {
    let time: Double // seconds
    let text: String
    var words: [WordTime]? = nil // only when the lyrics file has word timings
}

enum Lyrics: Equatable, Codable {
    case synced([LyricLine])
    case plain([String])
    case instrumental
    case notFound
}

/// Parses LRC text: "[mm:ss.xx]words", including several timestamps on one line.
enum LRCParser {
    private static let stamp = try! NSRegularExpression(pattern: #"\[(\d+):(\d+(?:[.:]\d+)?)\]"#)
    private static let wordStamp = try! NSRegularExpression(pattern: #"<(\d+):(\d+(?:[.:]\d+)?)>"#)

    private static func seconds(_ ns: NSString, _ m: NSTextCheckingResult) -> Double {
        let min = Double(ns.substring(with: m.range(at: 1))) ?? 0
        let sec = Double(ns.substring(with: m.range(at: 2)).replacingOccurrences(of: ":", with: ".")) ?? 0
        return min * 60 + sec
    }

    /// Strips `<mm:ss.xx>` word tags from a line, noting where each word starts.
    private static func splitWords(_ raw: String) -> (String, [WordTime]?) {
        let ns = raw as NSString
        let matches = wordStamp.matches(in: raw, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return (raw, nil) }
        var text = "", words: [WordTime] = [], cursor = 0
        for m in matches {
            text += ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
            words.append(WordTime(time: seconds(ns, m), offset: text.count))
            cursor = m.range.location + m.range.length
        }
        text += ns.substring(from: cursor)
        // Trim leading spaces without breaking the offsets.
        let lead = text.prefix(while: { $0 == " " }).count
        let trimmed = String(text.dropFirst(lead)).trimmingCharacters(in: .whitespaces)
        let shifted = words.map { WordTime(time: $0.time, offset: max(0, min(trimmed.count, $0.offset - lead))) }
        return (trimmed, shifted)
    }

    static func parse(_ lrc: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        for raw in lrc.components(separatedBy: .newlines) {
            let ns = raw as NSString
            let matches = stamp.matches(in: raw, range: NSRange(location: 0, length: ns.length))
            guard let last = matches.last else { continue }
            let (text, words) = splitWords(ns.substring(from: last.range.location + last.range.length)
                .trimmingCharacters(in: .whitespaces))
            for m in matches {
                // Repeated lines reuse word timings only for the first timestamp.
                lines.append(LyricLine(time: seconds(ns, m), text: text, words: m == matches[0] ? words : nil))
            }
        }
        return lines.sorted { $0.time < $1.time }
    }
}

/// Fetches lyrics from LRCLIB (https://lrclib.net), a free, keyless lyrics database.
final class LyricsClient {
    private struct Record: Decodable {
        let duration: Double?
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?
    }

    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpAdditionalHeaders = ["User-Agent": "FloatingLyrics/1.0 (open-source macOS app)"]
        c.timeoutIntervalForRequest = 10
        return URLSession(configuration: c)
    }()

    /// Returns nil when LRCLIB couldn't be reached, so the caller can retry instead of caching "not found".
    func fetch(_ track: Track) async -> Lyrics? {
        var reachable = false
        // 1. Exact match on title, artist, album and duration.
        if let r: Record = await get("get", [
            "track_name": track.name, "artist_name": track.artist,
            "album_name": track.album, "duration": String(Int(track.duration.rounded()))
        ], reachable: &reachable), let l = convert(r) {
            return l
        }
        // 2. Search, prefer a synced result whose length is within 3s of the track.
        if let results: [Record] = await get("search", [
            "track_name": track.name, "artist_name": track.artist
        ], reachable: &reachable) {
            let close = results.filter { abs(($0.duration ?? 0) - track.duration) <= 3 }
            let ranked = close.filter { $0.syncedLyrics?.isEmpty == false } + close + results
            for r in ranked { if let l = convert(r) { return l } }
        }
        return reachable ? .notFound : nil
    }

    private func convert(_ r: Record) -> Lyrics? {
        if r.instrumental == true { return .instrumental }
        if let s = r.syncedLyrics, case let lines = LRCParser.parse(s), !lines.isEmpty {
            return .synced(lines)
        }
        if let p = r.plainLyrics, !p.isEmpty {
            return .plain(p.components(separatedBy: .newlines))
        }
        return nil
    }

    /// `reachable` turns true once LRCLIB gives any real answer (a 404 counts: it means "no lyrics").
    private func get<T: Decodable>(_ path: String, _ query: [String: String], reachable: inout Bool) async -> T? {
        var c = URLComponents(string: "https://lrclib.net/api/\(path)")!
        c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = c.url,
              let (data, resp) = try? await session.data(from: url),
              let status = (resp as? HTTPURLResponse)?.statusCode else { return nil }
        if status == 200 || status == 404 { reachable = true }
        guard status == 200 else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
