using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Threading;

namespace FloatingLyrics
{
    /// One karaoke line plus what's needed to work out, at any instant, how much is sung.
    public sealed record KaraokeLine(LyricLine Line, double? Next)
    {
        /// Characters sung at song time `p`, fractional so the fill can glide between letters.
        /// Uses word timings when the lyrics have them; otherwise assumes an even singing pace.
        public double Sung(double p)
        {
            double n = Line.Text.Length;
            var w = Line.Words;
            if (w != null && w.Count > 0)
            {
                int k = w.FindLastIndex(x => x.Time <= p);
                if (k < 0) return 0;
                double endTime = k + 1 < w.Count ? w[k + 1].Time : (Next ?? w[k].Time + 1);
                double endChar = k + 1 < w.Count ? w[k + 1].Offset : n;
                double f = Math.Clamp((p - w[k].Time) / Math.Max(0.05, endTime - w[k].Time), 0, 1);
                return w[k].Offset + (endChar - w[k].Offset) * f;
            }
            // No word timings: ~0.065s per character at "Normal" pace (Settings scales it),
            // start a touch early, and always finish before the next line begins.
            double pace = 0.065 / Math.Max(0.4, Settings.Shared.KaraokePace);
            double start = Line.Time - 0.1;
            double gap = (Next ?? Line.Time + 6) - start;
            double span = Math.Max(0.3, Math.Min(gap * 0.85, n * pace + 0.2));
            return n * Math.Clamp((p - start) / span, 0, 1);
        }
    }

    /// Polls Spotify and Apple Music, fetches lyrics on track change and picks the current line.
    public sealed class Controller
    {
        static Settings S => Settings.Shared;

        readonly LyricsWindow win;
        readonly MediaReader reader = new();
        readonly LyricsClient client = new();
        readonly LyricsStore store = new();
        readonly DispatcherTimer pollTimer = new() { Interval = TimeSpan.FromMilliseconds(500) };
        readonly DispatcherTimer tickTimer = new() { Interval = TimeSpan.FromMilliseconds(50) };

        public Track? Track { get; private set; }
        public event Action<Track?>? TrackChanged;
        public event Action<double>? OffsetChanged;

        Lyrics? lyrics;
        CancellationTokenSource? lookup;
        CancellationTokenSource? artwork;
        bool isPlaying, polling;
        double polledPosition;
        DateTime polledAt = DateTime.UtcNow;
        DateTime lastPlayingAt = DateTime.MinValue;
        string? source; // which app we're following

        /// Lyrics often feel late by a beat; show each line slightly early.
        /// Three Lines needs more: you read the whole line before it's sung.
        double LeadIn => S.Mode == DisplayMode.ThreeLines ? S.ThreeLinesLead : 0.25;
        static readonly TimeSpan SkipDebounce = TimeSpan.FromMilliseconds(400);
        static readonly TimeSpan RetryAfter = TimeSpan.FromSeconds(15);

        public Controller(LyricsWindow window)
        {
            win = window;
            win.Clock = () => Position(DateTime.UtcNow) + Offset;
        }

        // Per-song timing nudge (positive = lyrics earlier)

        public double Offset => Track != null && S.Offsets.TryGetValue(Track.Id, out var o) ? o : 0;

        public void Nudge(double seconds)
        {
            if (Track == null) return;
            var v = Math.Round((Offset + seconds) * 100) / 100;
            if (v == 0) S.Offsets.Remove(Track.Id); else S.Offsets[Track.Id] = v;
            S.Commit();
            OffsetChanged?.Invoke(Offset);
            Render();
        }

        public void ResetOffset()
        {
            if (Track == null) return;
            S.Offsets.Remove(Track.Id);
            S.Commit();
            OffsetChanged?.Invoke(0);
            Render();
        }

        public void Start()
        {
            pollTimer.Tick += (_, _) => Poll();
            tickTimer.Tick += (_, _) => Render();
            pollTimer.Start();
            tickTimer.Start();
            Poll();
        }

        async void Poll()
        {
            if (polling) return;
            polling = true;
            try
            {
                var snaps = await reader.ReadAllAsync();
                var snap = Choose(snaps);
                // Players' reported position wobbles a little each read. While playing normally,
                // keep our own steady clock and only resync on a real jump (seek, pause).
                var drift = Math.Abs(Position(DateTime.UtcNow) - snap.Position);
                if (!(isPlaying && snap.IsPlaying && snap.Track == Track && drift < 0.3))
                {
                    polledPosition = snap.Position;
                    polledAt = DateTime.UtcNow;
                }
                isPlaying = snap.IsPlaying;

                if (snap.Track != Track)
                {
                    Track = snap.Track;
                    source = Track?.Source;
                    lyrics = null;
                    lookup?.Cancel();
                    TrackChanged?.Invoke(Track);
                    OffsetChanged?.Invoke(Offset);
                    if (Track != null) Load(Track);
                    LoadArtwork(snap);
                }
                if (Track == null)
                {
                    var err = reader.LastError;
                    Show(err ?? "", "", "", err == null ? "" : "Windows media sessions unavailable");
                }
                UpdateHidden(reader.LastError != null);
            }
            finally { polling = false; }
        }

        /// Applies the auto-hide rules. Never hides an error or a window you're moving.
        void UpdateHidden(bool hasError)
        {
            if (isPlaying) lastPlayingAt = DateTime.UtcNow;
            bool paused = (DateTime.UtcNow - lastPlayingAt).TotalSeconds > 2; // gaps between songs don't count
            bool noLyrics = Track != null && lyrics != null &&
                            (lyrics.Kind == LyricsKind.NotFound || lyrics.Kind == LyricsKind.Instrumental);
            bool hide = !hasError && !win.Unlocked &&
                        ((S.HideWhenPaused && paused) || (S.HideWhenNoLyrics && noLyrics));
            win.SetHidden(hide);
        }

        /// Whichever app is playing wins; if both are, stay with the current one.
        /// When neither is playing, keep showing the paused track.
        Snapshot Choose(List<Snapshot> snaps)
        {
            bool Same(Snapshot s) => s.Track?.Source == source;
            return snaps.FirstOrDefault(s => s.IsPlaying && Same(s))
                ?? snaps.FirstOrDefault(s => s.IsPlaying)
                ?? snaps.FirstOrDefault(s => s.Track != null && Same(s))
                ?? snaps.FirstOrDefault(s => s.Track != null)
                ?? new Snapshot(null, false, 0, null);
        }

        async void LoadArtwork(Snapshot snap)
        {
            artwork?.Cancel();
            win.AlbumColour = null;
            var t = Track;
            if (t == null || t.IsAd || snap.Session == null) return;
            var cts = artwork = new CancellationTokenSource();
            // The cover often arrives a moment after the title; try a few times.
            for (int attempt = 0; attempt < 3 && !cts.IsCancellationRequested; attempt++)
            {
                try { await Task.Delay(TimeSpan.FromSeconds(1 + attempt), cts.Token); } catch { return; }
                var data = await MediaReader.ArtworkAsync(snap.Session);
                if (cts.IsCancellationRequested || Track != t) return;
                if (data == null) continue;
                win.AlbumColour = AlbumColour.From(data);
                return;
            }
        }

        async void Load(Track t)
        {
            if (t.IsAd) { Show("", "", "", ""); return; }
            if (store.Get(t.Id) is { } saved) { lyrics = saved; return; }
            Show("", "♪", "", "Looking up lyrics…");
            var cts = lookup = new CancellationTokenSource();
            try
            {
                await Task.Delay(SkipDebounce, cts.Token); // fast skipping costs nothing
                while (!cts.IsCancellationRequested)
                {
                    var result = await client.FetchAsync(t, cts.Token);
                    if (result != null)
                    {
                        store.Put(t.Id, result);
                        if (Track == t) lyrics = result;
                        return;
                    }
                    // LRCLIB unreachable: say so, then try again while this song is still playing.
                    if (Track == t) Show("", "♪", "", "Can't reach LRCLIB, retrying…");
                    await Task.Delay(RetryAfter, cts.Token);
                }
            }
            catch (OperationCanceledException) { }
        }

        double Position(DateTime now) =>
            isPlaying ? polledPosition + (now - polledAt).TotalSeconds : polledPosition;

        void Render()
        {
            var t = Track;
            if (t == null || lyrics == null || t.IsAd) return;
            var nudgeNote = Offset == 0 ? "" : $"Timing {Offset:+0.00;-0.00}s";
            switch (lyrics.Kind)
            {
                case LyricsKind.Synced:
                {
                    var lines = lyrics.Lines;
                    var p = Position(DateTime.UtcNow) + LeadIn + Offset;
                    int i = lines.FindLastIndex(l => l.Time <= p);
                    if (i < 0) { Show("", "♪", lines.FirstOrDefault()?.Text ?? "", nudgeNote); return; }
                    var line = lines[i];
                    Show(i > 0 ? lines[i - 1].Text : "",
                         line.Text.Length == 0 ? "♪" : line.Text,
                         i + 1 < lines.Count ? lines[i + 1].Text : "",
                         nudgeNote,
                         line.Text.Length == 0 ? null
                             : new KaraokeLine(line, i + 1 < lines.Count ? lines[i + 1].Time : null));
                    break;
                }
                case LyricsKind.Plain:
                {
                    // No timestamps: walk through the lyrics in proportion to the song's progress.
                    var lines = lyrics.Plain.Where(l => l.Trim().Length > 0).ToList();
                    if (lines.Count == 0 || t.Duration <= 0) return;
                    var p = Math.Max(0, Position(DateTime.UtcNow) + Offset);
                    int i = Math.Min(lines.Count - 1, (int)(p / t.Duration * lines.Count));
                    Show(i > 0 ? lines[i - 1] : "", lines[i], i + 1 < lines.Count ? lines[i + 1] : "",
                         "Unsynced lyrics, timing approximate");
                    break;
                }
                case LyricsKind.Instrumental:
                    Show("", "♪ Instrumental ♪", "", t.Name);
                    break;
                case LyricsKind.NotFound:
                    Show("", "No lyrics found", "", $"{t.Name} · {t.Artist}");
                    break;
            }
        }

        void Show(string prev, string cur, string next, string note, KaraokeLine? karaoke = null) =>
            win.ShowLines(prev, cur, next, note, karaoke);
    }
}
