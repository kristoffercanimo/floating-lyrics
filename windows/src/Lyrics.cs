using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace FloatingLyrics
{
    /// A word start inside a line, from "enhanced" LRC (`<mm:ss.xx>` before each word).
    public sealed record WordTime(double Time, int Offset);

    public sealed record LyricLine(double Time, string Text, List<WordTime>? Words = null);

    public enum LyricsKind { Synced, Plain, Instrumental, NotFound }

    public sealed class Lyrics
    {
        public LyricsKind Kind { get; set; }
        public List<LyricLine> Lines { get; set; } = new();
        public List<string> Plain { get; set; } = new();

        public static Lyrics Instrumental => new() { Kind = LyricsKind.Instrumental };
        public static Lyrics NotFound => new() { Kind = LyricsKind.NotFound };
    }

    /// Parses LRC text: "[mm:ss.xx]words", including several timestamps on one line.
    public static class LrcParser
    {
        static readonly Regex Stamp = new(@"\[(\d+):(\d+(?:[.:]\d+)?)\]", RegexOptions.Compiled);
        static readonly Regex WordStamp = new(@"<(\d+):(\d+(?:[.:]\d+)?)>", RegexOptions.Compiled);

        static double Seconds(Match m) =>
            double.Parse(m.Groups[1].Value, CultureInfo.InvariantCulture) * 60 +
            double.Parse(m.Groups[2].Value.Replace(':', '.'), CultureInfo.InvariantCulture);

        /// Strips `<mm:ss.xx>` word tags from a line, noting where each word starts.
        static (string, List<WordTime>?) SplitWords(string raw)
        {
            var matches = WordStamp.Matches(raw);
            if (matches.Count == 0) return (raw, null);
            var text = "";
            var words = new List<WordTime>();
            int cursor = 0;
            foreach (Match m in matches)
            {
                text += raw.Substring(cursor, m.Index - cursor);
                words.Add(new WordTime(Seconds(m), text.Length));
                cursor = m.Index + m.Length;
            }
            text += raw.Substring(cursor);
            int lead = text.Length - text.TrimStart(' ').Length;
            var trimmed = text.Trim();
            return (trimmed, words.Select(w => w with { Offset = Math.Clamp(w.Offset - lead, 0, trimmed.Length) }).ToList());
        }

        public static List<LyricLine> Parse(string lrc)
        {
            var lines = new List<LyricLine>();
            foreach (var raw in lrc.Split('\n'))
            {
                var row = raw.TrimEnd('\r');
                var matches = Stamp.Matches(row);
                if (matches.Count == 0) continue;
                var last = matches[matches.Count - 1];
                var (text, words) = SplitWords(row.Substring(last.Index + last.Length).Trim());
                for (int i = 0; i < matches.Count; i++)
                    // Repeated lines reuse word timings only for the first timestamp.
                    lines.Add(new LyricLine(Seconds(matches[i]), text, i == 0 ? words : null));
            }
            return lines.OrderBy(l => l.Time).ToList();
        }
    }

    /// Fetches lyrics from LRCLIB (https://lrclib.net), a free, keyless lyrics database.
    public sealed class LyricsClient
    {
        sealed class Record
        {
            [JsonPropertyName("duration")] public double? Duration { get; set; }
            [JsonPropertyName("instrumental")] public bool? Instrumental { get; set; }
            [JsonPropertyName("plainLyrics")] public string? PlainLyrics { get; set; }
            [JsonPropertyName("syncedLyrics")] public string? SyncedLyrics { get; set; }
        }

        readonly HttpClient http;

        public LyricsClient()
        {
            http = new HttpClient { Timeout = TimeSpan.FromSeconds(10) };
            http.DefaultRequestHeaders.UserAgent.ParseAdd("FloatingLyrics/1.1 (open-source Windows app)");
        }

        /// Returns null when LRCLIB couldn't be reached, so the caller can retry instead of caching "not found".
        public async Task<Lyrics?> FetchAsync(Track t, CancellationToken ct)
        {
            bool reachable = false;
            // 1. Exact match on title, artist, album and duration.
            var (r, ok1) = await GetAsync<Record>("get", new()
            {
                ["track_name"] = t.Name, ["artist_name"] = t.Artist, ["album_name"] = t.Album,
                ["duration"] = ((int)Math.Round(t.Duration)).ToString(CultureInfo.InvariantCulture)
            }, ct);
            reachable |= ok1;
            if (r != null && Convert(r) is { } exact) return exact;

            // 2. Search, prefer a synced result whose length is within 3s of the track.
            var (results, ok2) = await GetAsync<List<Record>>("search", new()
            {
                ["track_name"] = t.Name, ["artist_name"] = t.Artist
            }, ct);
            reachable |= ok2;
            if (results != null)
            {
                var close = results.Where(x => Math.Abs((x.Duration ?? 0) - t.Duration) <= 3).ToList();
                var ranked = close.Where(x => !string.IsNullOrEmpty(x.SyncedLyrics)).Concat(close).Concat(results);
                foreach (var x in ranked)
                    if (Convert(x) is { } l) return l;
            }
            return reachable ? Lyrics.NotFound : null;
        }

        static Lyrics? Convert(Record r)
        {
            if (r.Instrumental == true) return Lyrics.Instrumental;
            if (!string.IsNullOrEmpty(r.SyncedLyrics))
            {
                var lines = LrcParser.Parse(r.SyncedLyrics);
                if (lines.Count > 0) return new Lyrics { Kind = LyricsKind.Synced, Lines = lines };
            }
            if (!string.IsNullOrEmpty(r.PlainLyrics))
                return new Lyrics { Kind = LyricsKind.Plain, Plain = r.PlainLyrics.Replace("\r", "").Split('\n').ToList() };
            return null;
        }

        /// `reachable` is true once LRCLIB gives any real answer (a 404 counts: it means "no lyrics").
        async Task<(T?, bool reachable)> GetAsync<T>(string path, Dictionary<string, string> query, CancellationToken ct) where T : class
        {
            var qs = string.Join("&", query.Select(kv => $"{kv.Key}={Uri.EscapeDataString(kv.Value)}"));
            try
            {
                using var resp = await http.GetAsync($"https://lrclib.net/api/{path}?{qs}", ct);
                bool reachable = resp.StatusCode is HttpStatusCode.OK or HttpStatusCode.NotFound;
                if (resp.StatusCode != HttpStatusCode.OK) return (null, reachable);
                var body = await resp.Content.ReadAsStringAsync(ct);
                return (JsonSerializer.Deserialize<T>(body), true);
            }
            catch { return (null, false); }
        }
    }

    /// Keeps looked-up lyrics on disk (%LOCALAPPDATA%\FloatingLyrics\Cache) so replays need no network.
    /// "Not found" results are kept for a week, then looked up again in case LRCLIB gained them.
    public sealed class LyricsStore
    {
        sealed class Entry
        {
            public Lyrics Lyrics { get; set; } = new();
            public DateTime SavedAt { get; set; }
        }

        readonly string dir = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "FloatingLyrics", "Cache");
        readonly Dictionary<string, Lyrics> memory = new();
        static readonly TimeSpan NotFoundTtl = TimeSpan.FromDays(7);

        string FileFor(string id) =>
            Path.Combine(dir, new string(id.Select(c => char.IsLetterOrDigit(c) ? c : '_').ToArray()) + ".json");

        public Lyrics? Get(string id)
        {
            if (memory.TryGetValue(id, out var l)) return l;
            try
            {
                var f = FileFor(id);
                if (!File.Exists(f)) return null;
                var e = JsonSerializer.Deserialize<Entry>(File.ReadAllText(f));
                if (e == null) return null;
                if (e.Lyrics.Kind == LyricsKind.NotFound && DateTime.UtcNow - e.SavedAt > NotFoundTtl) return null;
                memory[id] = e.Lyrics;
                return e.Lyrics;
            }
            catch { return null; }
        }

        public void Put(string id, Lyrics lyrics)
        {
            memory[id] = lyrics;
            try
            {
                Directory.CreateDirectory(dir);
                File.WriteAllText(FileFor(id), JsonSerializer.Serialize(new Entry { Lyrics = lyrics, SavedAt = DateTime.UtcNow }));
            }
            catch { /* best effort */ }
        }
    }
}
