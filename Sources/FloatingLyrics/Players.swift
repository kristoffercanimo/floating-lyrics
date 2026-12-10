import AppKit

struct Track: Equatable {
    let id: String        // prefixed by player, e.g. "spotify:track:…" or "music:…"
    let name: String
    let artist: String
    let album: String
    let duration: Double  // seconds
    let source: Player
}

enum Player: String {
    case spotify = "Spotify"
    case music = "Music"

    var bundleID: String { self == .spotify ? "com.spotify.client" : "com.apple.Music" }

    /// Checked before any AppleScript: naming an app that isn't installed makes macOS
    /// ask "Where is Spotify?", and naming one that's closed could launch it.
    var isRunning: Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == bundleID }
    }
}

struct PlayerSnapshot {
    let track: Track?
    let isPlaying: Bool
    let position: Double // seconds
}

/// Reads a music app's state over AppleScript. Never launches the app.
final class PlayerReader {
    let player: Player
    private static let sep = "\u{1F}" // unit separator, never appears in titles
    private let source: String
    private lazy var script: NSAppleScript? = {
        let s = NSAppleScript(source: source)
        s?.compileAndReturnError(nil) // only ever compiled once the app is running
        return s
    }()

    /// Last AppleScript error, e.g. -1743 when Automation permission was denied.
    private(set) var lastError: String?

    init(_ player: Player) {
        self.player = player
        // Both apps return: state, id, name, artist, album, duration (s), position (s).
        let (idExpr, durExpr) = player == .spotify
            ? ("(id of t)", "((duration of t) / 1000)") // Spotify reports duration in ms
            : ("(persistent ID of t)", "(duration of t)")
        source = """
        if application id "\(player.bundleID)" is running then
            tell application id "\(player.bundleID)"
                set s to player state as string
                if s is "stopped" then return "stopped"
                set t to current track
                set d to ASCII character 31
                return s & d & \(idExpr) & d & (name of t) & d & (artist of t) & d & (album of t) & d & \(durExpr) & d & (player position as string)
            end tell
        else
            return "not running"
        end if
        """
    }

    func read() -> PlayerSnapshot {
        let none = PlayerSnapshot(track: nil, isPlaying: false, position: 0)
        guard player.isRunning else { lastError = nil; return none }
        var err: NSDictionary?
        guard let out = script?.executeAndReturnError(&err).stringValue else {
            if let code = err?[NSAppleScript.errorNumber] as? Int {
                // -1728: Music has no current track (e.g. nothing queued). Not worth reporting.
                lastError = code == -1743
                    ? "Allow Floating Lyrics to control \(player.rawValue) in System Settings › Privacy & Security › Automation"
                    : code == -1728 ? nil : "\(player.rawValue) error \(code)"
            }
            return none
        }
        lastError = nil
        let parts = out.components(separatedBy: Self.sep)
        guard parts.count == 7 else { return none }
        func num(_ s: String) -> Double { Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        let id = player == .spotify ? parts[1] : "music:\(parts[1])"
        let track = Track(id: id, name: parts[2], artist: parts[3], album: parts[4],
                          duration: num(parts[5]), source: player)
        return PlayerSnapshot(track: track, isPlaying: parts[0] == "playing", position: num(parts[6]))
    }

    /// The current track's cover art, for album colours.
    /// AppleScript runs on the main thread; the Spotify image downloads in the background.
    func artwork() async -> Data? {
        let player = self.player
        let (urlString, raw): (String?, Data?) = await MainActor.run {
            guard player.isRunning else { return (nil, nil) }
            let source = player == .spotify
                ? "tell application id \"com.spotify.client\" to return artwork url of current track"
                : "tell application id \"com.apple.Music\" to return raw data of artwork 1 of current track"
            var err: NSDictionary?
            guard let r = NSAppleScript(source: source)?.executeAndReturnError(&err), err == nil else { return (nil, nil) }
            return player == .spotify ? (r.stringValue, nil) : (nil, r.data.isEmpty ? nil : r.data)
        }
        if let raw { return raw }
        guard let s = urlString, let url = URL(string: s),
              let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        return data
    }
}
