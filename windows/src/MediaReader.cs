using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using Windows.Media.Control;

namespace FloatingLyrics
{
    public sealed record Track(string Id, string Name, string Artist, string Album, double Duration, string Source)
    {
        /// Spotify's free tier plays ads through the same session.
        public bool IsAd => Source == "Spotify" &&
            (Artist.Length == 0 || Name.Equals("Advertisement", StringComparison.OrdinalIgnoreCase) ||
             Artist.Equals("Spotify", StringComparison.OrdinalIgnoreCase));
    }

    public sealed record Snapshot(Track? Track, bool IsPlaying, double Position,
                                  GlobalSystemMediaTransportControlsSession? Session);

    /// Reads what's playing from Windows' media sessions (the same source as the volume flyout).
    /// Only Spotify and Apple Music are followed, so a YouTube tab doesn't take over.
    public sealed class MediaReader
    {
        GlobalSystemMediaTransportControlsSessionManager? manager;
        public string? LastError { get; private set; }

        public static string? SourceName(string appId)
        {
            if (appId.Contains("Spotify", StringComparison.OrdinalIgnoreCase)) return "Spotify";
            if (appId.Contains("AppleMusic", StringComparison.OrdinalIgnoreCase) ||
                appId.Contains("iTunes", StringComparison.OrdinalIgnoreCase)) return "Apple Music";
            return null;
        }

        public async Task<List<Snapshot>> ReadAllAsync()
        {
            var list = new List<Snapshot>();
            try
            {
                manager ??= await GlobalSystemMediaTransportControlsSessionManager.RequestAsync();
                LastError = null;
                foreach (var s in manager.GetSessions())
                {
                    var source = SourceName(s.SourceAppUserModelId ?? "");
                    if (source == null) continue;
                    var props = await s.TryGetMediaPropertiesAsync();
                    if (props == null || string.IsNullOrWhiteSpace(props.Title)) continue;
                    var tl = s.GetTimelineProperties();
                    var playing = s.GetPlaybackInfo()?.PlaybackStatus ==
                                  GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing;
                    double duration = Math.Max(0, (tl.EndTime - tl.StartTime).TotalSeconds);
                    double pos = (tl.Position - tl.StartTime).TotalSeconds;
                    // Players report the position only on changes; add the time since then.
                    if (playing && tl.LastUpdatedTime.Year > 2000)
                    {
                        var since = (DateTimeOffset.Now - tl.LastUpdatedTime).TotalSeconds;
                        if (since > 0) pos += since;
                    }
                    if (duration > 0) pos = Math.Min(pos, duration);
                    pos = Math.Max(0, pos);
                    var artist = props.Artist ?? "";
                    var album = props.AlbumTitle ?? "";
                    var id = $"{source}|{artist}|{props.Title}|{album}|{Math.Round(duration)}";
                    list.Add(new Snapshot(new Track(id, props.Title, artist, album, duration, source), playing, pos, s));
                }
            }
            catch (Exception e)
            {
                LastError = "Can't read media sessions: " + e.Message;
                manager = null;
            }
            return list;
        }

        /// The cover image of the session's current track, or null.
        public static async Task<byte[]?> ArtworkAsync(GlobalSystemMediaTransportControlsSession s)
        {
            try
            {
                var props = await s.TryGetMediaPropertiesAsync();
                if (props?.Thumbnail == null) return null;
                using var winStream = await props.Thumbnail.OpenReadAsync();
                using var stream = winStream.AsStreamForRead();
                using var ms = new MemoryStream();
                await stream.CopyToAsync(ms);
                return ms.ToArray();
            }
            catch { return null; }
        }
    }
}
