using System;
using System.IO;
using System.Reflection;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Microsoft.Win32;
using Forms = System.Windows.Forms;

namespace FloatingLyrics
{
    /// The tray icon and its menu, the global shortcut and the keep-on-top timer.
    public sealed class Shell : IDisposable
    {
        static Settings S => Settings.Shared;

        LyricsWindow win = null!;
        Controller controller = null!;
        Forms.NotifyIcon tray = null!;
        SettingsWindow? settingsWindow;
        WelcomeWindow? welcomeWindow;
        readonly DispatcherTimer topTimer = new() { Interval = TimeSpan.FromSeconds(1) };
        HotkeyChoice registered = HotkeyChoice.Off;
        const int HotkeyId = 0x464C; // "FL"

        readonly Forms.ToolStripMenuItem trackItem = new("Nothing playing") { Enabled = false };
        readonly Forms.ToolStripMenuItem showItem = new("Show Lyrics") { Checked = true };
        readonly Forms.ToolStripMenuItem lockItem = new("Unlock to Move");
        readonly Forms.ToolStripMenuItem styleMenu = new("Style");
        readonly Forms.ToolStripMenuItem positionMenu = new("Position");
        readonly Forms.ToolStripMenuItem timingItem = new("Timing: as published") { Enabled = false };
        readonly Forms.ToolStripMenuItem earlierItem = new("Show Lyrics Earlier (0.25s)");
        readonly Forms.ToolStripMenuItem laterItem = new("Show Lyrics Later (0.25s)");
        readonly Forms.ToolStripMenuItem resetItem = new("Reset Timing") { Enabled = false };
        readonly Forms.ToolStripMenuItem startupItem = new("Start with Windows");

        public static Stream? IconStream() =>
            Assembly.GetExecutingAssembly().GetManifestResourceStream("AppIcon.ico");

        public static BitmapFrame? WindowIcon()
        {
            using var s = IconStream();
            return s == null ? null : BitmapFrame.Create(s, BitmapCreateOptions.None, BitmapCacheOption.OnLoad);
        }

        public void Start()
        {
            win = new LyricsWindow();
            win.Show();
            controller = new Controller(win);
            BuildTray();

            controller.TrackChanged += t =>
            {
                var title = t == null ? "Nothing playing" : $"{t.Name} · {t.Artist}";
                trackItem.Text = title.Length > 60 ? title[..57] + "…" : title;
                tray.Text = t == null ? "Floating Lyrics" : Clip("Floating Lyrics: " + title, 120);
            };
            controller.OffsetChanged += o =>
            {
                timingItem.Text = o == 0 ? "Timing: as published (this song)"
                    : $"Timing: {Math.Abs(o):0.00}s {(o > 0 ? "earlier" : "later")} (this song)";
                resetItem.Enabled = o != 0;
            };

            // Global shortcut, delivered to the lyrics window's message loop.
            HwndSource.FromHwnd(new WindowInteropHelper(win).Handle)?.AddHook(WndProc);
            RegisterHotkey();
            S.Changed += () => { if (S.Hotkey != registered) RegisterHotkey(); };

            Startup.Refresh();
            controller.Start();
            topTimer.Tick += (_, _) => win.KeepOnTop();
            topTimer.Start();

            if (!S.WelcomeShown)
            {
                S.WelcomeShown = true;
                S.Commit();
                OpenWelcome();
            }
        }

        static string Clip(string s, int max) => s.Length > max ? s[..(max - 1)] + "…" : s;

        void BuildTray()
        {
            using var iconStream = IconStream();
            var menu = new Forms.ContextMenuStrip();
            menu.Items.Add(trackItem);
            menu.Items.Add(new Forms.ToolStripSeparator());

            showItem.Click += (_, _) => ToggleShown();
            lockItem.Click += (_, _) => ToggleLock();
            menu.Items.Add(showItem);
            menu.Items.Add(lockItem);

            foreach (var (mode, label) in new[] { (DisplayMode.ThreeLines, "Three Lines"), (DisplayMode.Karaoke, "Karaoke") })
            {
                var item = new Forms.ToolStripMenuItem(label) { Tag = mode };
                item.Click += (_, _) => { S.Mode = mode; S.Commit(); };
                styleMenu.DropDownItems.Add(item);
            }
            menu.Items.Add(styleMenu);

            foreach (var (p, label) in new[]
                     {
                         (Placement.TopCentre, "Top Centre"), (Placement.DeadCentre, "Dead Centre"),
                         (Placement.BottomCentre, "Bottom Centre")
                     })
            {
                var item = new Forms.ToolStripMenuItem(label) { Tag = p };
                item.Click += (_, _) => win.Place(p);
                positionMenu.DropDownItems.Add(item);
            }
            menu.Items.Add(positionMenu);
            menu.Items.Add(new Forms.ToolStripSeparator());

            earlierItem.Click += (_, _) => controller.Nudge(0.25);
            laterItem.Click += (_, _) => controller.Nudge(-0.25);
            resetItem.Click += (_, _) => controller.ResetOffset();
            menu.Items.AddRange(new Forms.ToolStripItem[] { timingItem, earlierItem, laterItem, resetItem });
            menu.Items.Add(new Forms.ToolStripSeparator());

            var settingsItem = new Forms.ToolStripMenuItem("Settings…");
            settingsItem.Click += (_, _) => OpenSettings();
            menu.Items.Add(settingsItem);
            startupItem.Click += (_, _) => Startup.Enabled = !Startup.Enabled;
            menu.Items.Add(startupItem);
            var welcomeItem = new Forms.ToolStripMenuItem("Welcome Guide…");
            welcomeItem.Click += (_, _) => OpenWelcome();
            menu.Items.Add(welcomeItem);
            var quitItem = new Forms.ToolStripMenuItem("Quit Floating Lyrics");
            quitItem.Click += (_, _) => Application.Current.Shutdown();
            menu.Items.Add(quitItem);

            // Tick the current style, position and startup state each time the menu opens.
            menu.Opening += (_, _) =>
            {
                foreach (Forms.ToolStripMenuItem i in styleMenu.DropDownItems) i.Checked = (DisplayMode)i.Tag! == S.Mode;
                foreach (Forms.ToolStripMenuItem i in positionMenu.DropDownItems) i.Checked = (Placement)i.Tag! == S.Placement;
                showItem.Checked = win.IsVisible;
                startupItem.Checked = Startup.Enabled;
            };

            tray = new Forms.NotifyIcon
            {
                Icon = iconStream != null ? new System.Drawing.Icon(iconStream, Forms.SystemInformation.SmallIconSize)
                                          : System.Drawing.SystemIcons.Application,
                Text = "Floating Lyrics",
                ContextMenuStrip = menu,
                Visible = true
            };
            tray.MouseClick += (_, e) => { if (e.Button == Forms.MouseButtons.Left) ToggleShown(); };
        }

        void ToggleShown()
        {
            win.Toggle();
            showItem.Checked = win.IsVisible;
        }

        void ToggleLock()
        {
            win.SetUnlocked(!win.Unlocked);
            lockItem.Text = win.Unlocked ? "Lock in Place" : "Unlock to Move";
            if (win.Unlocked && !win.IsVisible) ToggleShown();
        }

        void OpenSettings()
        {
            if (settingsWindow == null)
            {
                settingsWindow = new SettingsWindow();
                settingsWindow.Closed += (_, _) => settingsWindow = null;
                settingsWindow.Show();
            }
            settingsWindow.Activate();
        }

        void OpenWelcome()
        {
            if (welcomeWindow == null)
            {
                welcomeWindow = new WelcomeWindow(OpenSettings, registered);
                welcomeWindow.Closed += (_, _) => welcomeWindow = null;
                welcomeWindow.Show();
            }
            welcomeWindow.Activate();
        }

        // MARK: Global shortcut

        public static string HotkeyLabel(HotkeyChoice c) => c switch
        {
            HotkeyChoice.CtrlAltL => "Ctrl+Alt+L",
            HotkeyChoice.CtrlShiftL => "Ctrl+Shift+L",
            HotkeyChoice.AltShiftL => "Alt+Shift+L",
            _ => "Off"
        };

        void RegisterHotkey()
        {
            var h = new WindowInteropHelper(win).Handle;
            Native.UnregisterHotKey(h, HotkeyId);
            registered = HotkeyChoice.Off;
            uint mods = S.Hotkey switch
            {
                HotkeyChoice.CtrlAltL => Native.MOD_CONTROL | Native.MOD_ALT,
                HotkeyChoice.CtrlShiftL => Native.MOD_CONTROL | Native.MOD_SHIFT,
                HotkeyChoice.AltShiftL => Native.MOD_ALT | Native.MOD_SHIFT,
                _ => 0
            };
            if (mods != 0 && Native.RegisterHotKey(h, HotkeyId, mods | Native.MOD_NOREPEAT, 0x4C /* L */))
                registered = S.Hotkey;
            showItem.Text = registered == HotkeyChoice.Off ? "Show Lyrics" : $"Show Lyrics ({HotkeyLabel(registered)} anywhere)";
        }

        IntPtr WndProc(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
        {
            if (msg == Native.WM_HOTKEY && wParam.ToInt32() == HotkeyId)
            {
                ToggleShown();
                handled = true;
            }
            return IntPtr.Zero;
        }

        public void Dispose()
        {
            S.Save();
            if (tray != null) { tray.Visible = false; tray.Dispose(); }
        }
    }

    /// "Start with Windows", via the current user's Run key (no admin needed).
    static class Startup
    {
        const string Key = @"Software\Microsoft\Windows\CurrentVersion\Run";
        const string Name = "FloatingLyrics";
        static string Command => $"\"{Environment.ProcessPath}\"";

        public static bool Enabled
        {
            get
            {
                using var k = Registry.CurrentUser.OpenSubKey(Key);
                return k?.GetValue(Name) != null;
            }
            set
            {
                using var k = Registry.CurrentUser.CreateSubKey(Key);
                if (value) k.SetValue(Name, Command); else k.DeleteValue(Name, false);
            }
        }

        /// If the .exe was moved since "Start with Windows" was turned on, point it at the new spot.
        public static void Refresh()
        {
            try { if (Enabled) Enabled = true; } catch { }
        }
    }
}
