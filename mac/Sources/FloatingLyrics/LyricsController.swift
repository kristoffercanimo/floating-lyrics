import Foundation
import Combine
import SwiftUI

enum DisplayMode: String, CaseIterable {
    case threeLines = "Three Lines"
    case karaoke = "Karaoke"
}

/// One karaoke line plus what's needed to work out, at any instant, how much is sung.
struct KaraokeLine: Equatable {
    let line: LyricLine
    let next: Double?

    /// Characters sung at song time `p`, fractional so the fill can glide between letters.
    /// Uses word timings when the lyrics have them; otherwise assumes an even singing pace.
    func sung(at p: Double) -> Double {
        let n = Double(line.text.count)
        if let w = line.words, !w.isEmpty {
            guard let k = w.lastIndex(where: { $0.time <= p }) else { return 0 }
            let endTime = k + 1 < w.count ? w[k + 1].time : (next ?? w[k].time + 1)
            let endChar = k + 1 < w.count ? Double(w[k + 1].offset) : n
            let f = min(1, max(0, (p - w[k].time) / max(0.05, endTime - w[k].time)))
            return Double(w[k].offset) + (endChar - Double(w[k].offset)) * f
        }
        // No word timings: assume ~0.065s per character at "Normal" pace (Settings scales it),
        // start a touch early, and always finish before the next line begins.
        let pace = 0.065 / max(0.4, Settings.shared.karaokePace)
        let start = line.time - 0.1
        let gap = (next ?? line.time + 6) - start
        let span = max(0.3, min(gap * 0.85, n * pace + 0.2))
        return n * min(1, max(0, (p - start) / span))
    }
}

/// What the floating window shows.
final class LyricsViewModel: ObservableObject {
    /// Faded out by an auto-hide rule (Settings › General).
    @Published var hidden = false
    /// Karaoke: the line being sung and when the next one starts; nil shows the line fully lit.
    @Published var karaoke: KaraokeLine?
    /// Accent from the current album cover (used when "Colour from album cover" is on).
    @Published var albumColour: Color?
    /// Song position (seconds, incl. the per-song nudge) at a given moment, read every frame.
    var clock: (Date) -> Double = { _ in 0 }
    @Published var previous = ""
    @Published var current = ""
    @Published var next = ""
    @Published var note = ""      // small caption, e.g. "Unsynced lyrics"
    @Published var unlocked = false
}

/// Polls Spotify and Apple Music, fetches lyrics on track change and picks the current line.
final class LyricsController {
    let model = LyricsViewModel()
    private(set) var track: Track?
    var onTrackChange: ((Track?) -> Void)?
    var onOffsetChange: ((Double) -> Void)?
    /// The current track's cover image, a moment after it changes.
    var onArtwork: ((Data) -> Void)?

    private let readers = [PlayerReader(.spotify), PlayerReader(.music)]
    private var artworkTask: Task<Void, Never>?
    private let client = LyricsClient()
    private let store = LyricsStore()
    private var lyrics: Lyrics?
    private var lookup: Task<Void, Never>?
    private(set) var isPlaying = false
    private var polledPosition = 0.0
    private var polledAt = Date()
    private var lastPlayingAt = Date.distantPast
    private var pollTimer: Timer?
    private var tickTimer: Timer?

    /// Lyrics often feel late by a beat; show each line slightly early.
    /// Three Lines needs more: you read the whole line before it's sung.
    /// Karaoke only switches lines early; its highlight follows the real position.
    private var leadIn: Double { Settings.shared.mode == .threeLines ? Settings.shared.threeLinesLead : 0.25 }
    /// Wait this long after a track change before looking it up, so fast skipping costs nothing.
    private let skipDebounce: UInt64 = 400_000_000
    private let retryAfter: UInt64 = 15_000_000_000

    // MARK: Per-song timing nudge (positive = lyrics earlier)

    private let offsetsKey = "trackOffsets"
    private var offsets: [String: Double] {
        get { UserDefaults.standard.dictionary(forKey: offsetsKey) as? [String: Double] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: offsetsKey) }
    }

    var offset: Double { track.flatMap { offsets[$0.id] } ?? 0 }

    func nudge(by seconds: Double) {
        guard let id = track?.id else { return }
        let value = ((offset + seconds) * 100).rounded() / 100
        offsets[id] = value == 0 ? nil : value
        onOffsetChange?(offset)
        render()
    }

    func resetOffset() {
        guard let id = track?.id else { return }
        offsets[id] = nil
        onOffsetChange?(0)
        render()
    }

    // MARK: Loop

    func start() {
        model.clock = { [weak self] date in
            guard let self else { return 0 }
            return self.position(at: date) + self.offset
        }
        poll()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.poll() }
        tickTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in self?.render() }
    }

    private func poll() {
        let snap = choose(readers.map { $0.read() })
        // Spotify's reported position wobbles by a few hundredths each poll. While playing
        // normally, keep our own steady clock and only resync on a real jump (seek, pause).
        let drift = abs(position(at: Date()) - snap.position)
        if !(isPlaying && snap.isPlaying && snap.track == track && drift < 0.3) {
            polledPosition = snap.position
            polledAt = Date()
        }
        isPlaying = snap.isPlaying

        if snap.track != track {
            track = snap.track
            lyrics = nil
            lookup?.cancel()
            onTrackChange?(track)
            onOffsetChange?(offset)
            if let t = track { load(t) }
            loadArtwork()
        }
        let error = readers.compactMap(\.lastError).first
        if track == nil {
            show(error ?? "", "", "", note: error == nil ? "" : "Permission needed")
        }
        updateHidden(hasError: error != nil)
    }

    /// Applies the auto-hide rules. Never hides an error or a window you're moving.
    private func updateHidden(hasError: Bool) {
        let s = Settings.shared
        if isPlaying { lastPlayingAt = Date() }
        let paused = Date().timeIntervalSince(lastPlayingAt) > 2 // brief gaps between songs don't count
        let noLyrics = track != nil && (lyrics == .notFound || lyrics == .instrumental)
        let hide = !hasError && !model.unlocked && (
            (s.hideWhenPaused && paused) ||
            (s.hideWhenNoLyrics && noLyrics) ||
            (s.hideInFullScreen && FullScreen.isActive)
        )
        if model.hidden != hide { model.hidden = hide }
    }

    /// Whichever app is playing wins; if both are, stay with the current one.
    /// When neither is playing, keep showing the paused track.
    private func choose(_ snaps: [PlayerSnapshot]) -> PlayerSnapshot {
        let same = { (s: PlayerSnapshot) in s.track?.source == self.track?.source }
        return snaps.first { $0.isPlaying && same($0) }
            ?? snaps.first { $0.isPlaying }
            ?? snaps.first { $0.track != nil && same($0) }
            ?? snaps.first { $0.track != nil }
            ?? PlayerSnapshot(track: nil, isPlaying: false, position: 0)
    }

    private func loadArtwork() {
        artworkTask?.cancel()
        model.albumColour = nil
        guard let t = track, !isAd, let reader = readers.first(where: { $0.player == t.source }) else { return }
        artworkTask = Task { [weak self] in
            // A streamed song's cover can lag behind the song itself, so ask again for a while.
            var found: Data?
            for wait in [0, 0.5, 1, 2, 4, 8] {
                if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
                if Task.isCancelled { return }
                if let d = await reader.artwork(), NSImage(data: d) != nil { found = d; break }
            }
            guard let data = found, !Task.isCancelled else { return }
            let colour = AlbumColour.from(data)
            await MainActor.run {
                guard let self, self.track == t else { return }
                self.onArtwork?(data)
                withAnimation(.easeInOut(duration: 0.6)) { self.model.albumColour = colour }
            }
        }
    }

    var isAd: Bool { track?.id.hasPrefix("spotify:ad:") == true }

    private func load(_ t: Track) {
        if isAd { show("", "", "", note: ""); return }
        if let saved = store.get(t.id) { lyrics = saved; return }
        show("", "♪", "", note: "Looking up lyrics…")
        lookup = Task { [weak self] in
            try? await Task.sleep(nanoseconds: self?.skipDebounce ?? 0)
            while !Task.isCancelled, let self {
                if let result = await self.client.fetch(t) {
                    await MainActor.run {
                        self.store.put(t.id, result)
                        if self.track == t { self.lyrics = result }
                    }
                    return
                }
                // LRCLIB unreachable: say so, then try again while this song is still playing.
                await MainActor.run {
                    if self.track == t { self.show("", "♪", "", note: "Can't reach LRCLIB, retrying…") }
                }
                try? await Task.sleep(nanoseconds: self.retryAfter)
            }
        }
    }

    private func position(at date: Date) -> Double {
        isPlaying ? polledPosition + date.timeIntervalSince(polledAt) : polledPosition
    }
    private var position: Double { position(at: Date()) }

    private func render() {
        guard let t = track, let lyrics, !isAd else { return }
        let nudgeNote = offset == 0 ? "" : String(format: "Timing %+.2fs", offset)
        switch lyrics {
        case .synced(let lines):
            let p = position + leadIn + offset
            guard let i = lines.lastIndex(where: { $0.time <= p }) else {
                show("", "♪", lines.first?.text ?? "", note: nudgeNote)
                return
            }
            show(i > 0 ? lines[i - 1].text : "",
                 lines[i].text.isEmpty ? "♪" : lines[i].text,
                 i + 1 < lines.count ? lines[i + 1].text : "",
                 note: nudgeNote,
                 karaoke: lines[i].text.isEmpty ? nil
                     : KaraokeLine(line: lines[i], next: i + 1 < lines.count ? lines[i + 1].time : nil))
        case .plain(let raw):
            // No timestamps: walk through the lyrics in proportion to the song's progress.
            let lines = raw.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            guard !lines.isEmpty, t.duration > 0 else { return }
            let p = max(0, position + offset)
            let i = min(lines.count - 1, Int(p / t.duration * Double(lines.count)))
            show(i > 0 ? lines[i - 1] : "", lines[i], i + 1 < lines.count ? lines[i + 1] : "",
                 note: "Unsynced lyrics, timing approximate")
        case .instrumental:
            show("", "♪ Instrumental ♪", "", note: t.name)
        case .notFound:
            show("", "No lyrics found", "", note: "\(t.name) · \(t.artist)")
        }
    }

    private func show(_ prev: String, _ cur: String, _ nxt: String, note: String, karaoke: KaraokeLine? = nil) {
        if model.karaoke != karaoke { model.karaoke = karaoke }
        if model.previous != prev { model.previous = prev }
        if model.current != cur { model.current = cur }
        if model.next != nxt { model.next = nxt }
        if model.note != note { model.note = note }
    }
}
