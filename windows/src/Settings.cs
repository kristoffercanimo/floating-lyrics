using System;
using System.Collections.Generic;
using System.IO;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Windows.Threading;

namespace FloatingLyrics
{
    public enum DisplayMode { ThreeLines, Karaoke }
    public enum Placement { TopCentre, DeadCentre, BottomCentre, Custom }
    public enum HotkeyChoice { Off, CtrlAltL, CtrlShiftL, AltShiftL }

    /// Everything the Settings window changes, saved to %APPDATA%\FloatingLyrics\settings.json.
    public sealed class Settings
    {
        public static Settings Shared { get; } = Load();

        public double TextScale { get; set; } = 1;
        public double WindowWidth { get; set; } = 900;
        public string ColourHex { get; set; } = "#FFFFFF";
        public bool AlbumColours { get; set; }
        public string FontFamily { get; set; } = "Segoe UI";
        /// Index into LyricsWindow.Weights (3 = Bold).
        public int FontWeight { get; set; } = 3;
        public double ShadowStrength { get; set; } = 1;
        public DisplayMode Mode { get; set; } = DisplayMode.ThreeLines;
        public double UnsungOpacity { get; set; } = 0.6;
        /// Karaoke fill speed when lyrics lack word timings: 1 = normal, 2 = twice as fast.
        public double KaraokePace { get; set; } = 1;
        /// How early Three Lines switches lines, so you can read before it's sung.
        public double ThreeLinesLead { get; set; } = 0.6;
        public bool HideWhenPaused { get; set; }
        public bool HideWhenNoLyrics { get; set; }
        public HotkeyChoice Hotkey { get; set; } = HotkeyChoice.CtrlAltL;
        public Placement Placement { get; set; } = Placement.BottomCentre;
        /// Top-left corner in screen pixels, used when Placement is Custom.
        public int CustomX { get; set; }
        public int CustomY { get; set; }
        public bool WelcomeShown { get; set; }
        /// Per-song timing nudge in seconds (positive = lyrics earlier), keyed by track id.
        public Dictionary<string, double> Offsets { get; set; } = new();

        /// Fires when anything changes, so the lyrics window can restyle itself.
        public event Action? Changed;

        static readonly string Dir = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "FloatingLyrics");
        static string FilePath => Path.Combine(Dir, "settings.json");
        static readonly JsonSerializerOptions Json = new()
        {
            WriteIndented = true,
            Converters = { new JsonStringEnumConverter() }
        };

        DispatcherTimer? saveTimer;

        static Settings Load()
        {
            try
            {
                if (File.Exists(FilePath))
                    return JsonSerializer.Deserialize<Settings>(File.ReadAllText(FilePath), Json) ?? new Settings();
            }
            catch { /* unreadable: start fresh */ }
            return new Settings();
        }

        /// Applies a change now and saves it shortly after (sliders change many times a second).
        public void Commit()
        {
            Changed?.Invoke();
            if (saveTimer == null)
            {
                saveTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(500) };
                saveTimer.Tick += (_, _) => { saveTimer.Stop(); Save(); };
            }
            saveTimer.Stop();
            saveTimer.Start();
        }

        public void Save()
        {
            try
            {
                Directory.CreateDirectory(Dir);
                var tmp = FilePath + ".tmp";
                File.WriteAllText(tmp, JsonSerializer.Serialize(this, Json));
                File.Move(tmp, FilePath, true);
            }
            catch { /* best effort */ }
        }

        public void ResetLook()
        {
            var d = new Settings();
            TextScale = d.TextScale; WindowWidth = d.WindowWidth; ColourHex = d.ColourHex;
            AlbumColours = d.AlbumColours; FontFamily = d.FontFamily; FontWeight = d.FontWeight;
            ShadowStrength = d.ShadowStrength; UnsungOpacity = d.UnsungOpacity;
            KaraokePace = d.KaraokePace; ThreeLinesLead = d.ThreeLinesLead;
            Commit();
        }
    }
}
