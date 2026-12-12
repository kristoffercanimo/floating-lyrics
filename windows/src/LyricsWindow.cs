using System;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Threading;
using Forms = System.Windows.Forms;

namespace FloatingLyrics
{
    /// The floating, click-through lyrics. Always on top: re-asserted every second so it stays
    /// above games in borderless mode (e.g. League of Legends), which keep pushing themselves forward.
    public sealed class LyricsWindow : Window
    {
        public static readonly FontWeight[] Weights =
            { FontWeights.Normal, FontWeights.Medium, FontWeights.SemiBold, FontWeights.Bold, FontWeights.Black };
        public static readonly string[] WeightNames = { "Regular", "Medium", "Semibold", "Bold", "Heavy" };

        static Settings S => Settings.Shared;

        /// Song position (seconds, incl. the per-song nudge) right now; read every frame in Karaoke.
        public Func<double> Clock { get; set; } = () => 0;
        public bool Unlocked { get; private set; }

        Color? albumColour;
        public Color? AlbumColour
        {
            get => albumColour;
            set { albumColour = value; ApplyStyle(); }
        }

        IntPtr hwnd;
        readonly Border root = new() { CornerRadius = new CornerRadius(18), Padding = new Thickness(24, 14, 24, 14) };
        readonly StackPanel stack = new() { VerticalAlignment = VerticalAlignment.Center };
        readonly TextBlock prevT = Line(), curT = Line(), nextT = Line(), noteT = Line();
        readonly TextBlock kBase = KLine(), kLit = KLine();
        readonly Grid kGrid = new() { HorizontalAlignment = HorizontalAlignment.Center };
        readonly Viewbox kBox = new() { Stretch = Stretch.Uniform, StretchDirection = StretchDirection.DownOnly };
        readonly GradientStop stopA = new(Colors.White, 0), stopB = new(Colors.Transparent, 0);

        string prev = "", cur = "", next = "", note = "";
        KaraokeLine? karaoke;
        double[] edges = { 0 }; // width of the karaoke line up to each character
        bool hidden, animating;

        static TextBlock Line() => new()
        {
            TextAlignment = TextAlignment.Center, TextWrapping = TextWrapping.Wrap,
            HorizontalAlignment = HorizontalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis
        };
        static TextBlock KLine() => new() { HorizontalAlignment = HorizontalAlignment.Center, TextWrapping = TextWrapping.NoWrap };

        public LyricsWindow()
        {
            Title = "Floating Lyrics";
            WindowStyle = WindowStyle.None;
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            Topmost = true;
            ShowInTaskbar = false;
            ShowActivated = false;
            ResizeMode = ResizeMode.NoResize;
            Focusable = false;
            WindowStartupLocation = WindowStartupLocation.Manual;
            Left = -10000; Top = -10000; // placed properly once it has a handle

            kLit.OpacityMask = new LinearGradientBrush
            {
                StartPoint = new Point(0, 0.5), EndPoint = new Point(1, 0.5),
                GradientStops = new GradientStopCollection { stopA, stopB }
            };
            kGrid.Children.Add(kBase);
            kGrid.Children.Add(kLit);
            kBox.Child = kGrid;
            prevT.Opacity = nextT.Opacity = 0.55;
            noteT.Margin = new Thickness(0, 4, 0, 0);
            foreach (var t in new UIElement[] { prevT, curT, kBox, nextT, noteT }) stack.Children.Add(t);
            curT.Margin = nextT.Margin = new Thickness(0, 6, 0, 0);
            root.Child = stack;
            Content = root;

            SourceInitialized += (_, _) =>
            {
                hwnd = new WindowInteropHelper(this).Handle;
                // Tool window: no taskbar button or Alt+Tab entry. No-activate: never steals focus
                // from your game. Transparent: clicks pass straight through.
                Native.SetExStyle(hwnd, Native.WS_EX_TOOLWINDOW | Native.WS_EX_NOACTIVATE |
                                        Native.WS_EX_LAYERED | Native.WS_EX_TRANSPARENT, 0);
            };
            Loaded += (_, _) => Place(S.Placement);
            MouseLeftButtonDown += OnDrag;
            S.Changed += ApplyStyle;
            ApplyStyle();
        }

        // MARK: Content

        public void ShowLines(string p, string c, string n, string nt, KaraokeLine? k)
        {
            if (p != prev) { prev = p; prevT.Text = p; }
            if (n != next) { next = n; nextT.Text = n; }
            if (nt != note) { note = nt; UpdateNote(); }
            if (c != cur)
            {
                cur = c;
                curT.Text = c;
                kBase.Text = kLit.Text = c;
                MeasureKaraoke();
                var fade = new DoubleAnimation(0.3, 1, TimeSpan.FromMilliseconds(150));
                curT.BeginAnimation(OpacityProperty, fade);
                kBox.BeginAnimation(OpacityProperty, fade);
            }
            if (!Equals(k, karaoke)) { karaoke = k; UpdateAnimating(); }
        }

        void UpdateNote()
        {
            noteT.Text = Unlocked ? "Drag to move · Lock in Place from the tray menu" : note;
            noteT.Opacity = Unlocked ? 0.8 : 0.6;
            noteT.Visibility = noteT.Text.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
        }

        // MARK: Karaoke sweep

        void MeasureKaraoke()
        {
            var text = kLit.Text ?? "";
            var face = new Typeface(kLit.FontFamily, kLit.FontStyle, kLit.FontWeight, kLit.FontStretch);
            double ppd = VisualTreeHelper.GetDpi(this).PixelsPerDip;
            edges = new double[text.Length + 1];
            for (int i = 1; i <= text.Length; i++)
                edges[i] = new FormattedText(text.Substring(0, i), CultureInfo.CurrentUICulture, FlowDirection.LeftToRight,
                                             face, kLit.FontSize, Brushes.White, ppd).WidthIncludingTrailingWhitespace;
            SetLit(karaoke == null ? 1 : LitAt());
        }

        /// Lit share of the line's width (0…1) now.
        double LitAt()
        {
            double total = edges[^1];
            if (karaoke == null || total <= 0) return 1;
            double chars = Math.Clamp(karaoke.Sung(Clock()), 0, edges.Length - 1);
            int i = (int)chars;
            double x = i + 1 < edges.Length ? edges[i] + (edges[i + 1] - edges[i]) * (chars - i) : total;
            return x / total;
        }

        void SetLit(double f)
        {
            double feather = 12 / Math.Max(1, edges[^1]); // soft 12px leading edge
            stopA.Offset = Math.Max(0, f - feather);
            stopB.Offset = Math.Min(1, Math.Max(f, feather));
            if (f >= 1) stopA.Offset = stopB.Offset = 1;
        }

        /// Redraw every frame only while a karaoke line is being sung; otherwise stay idle.
        void UpdateAnimating()
        {
            bool want = S.Mode == DisplayMode.Karaoke && karaoke != null && !hidden && IsVisible;
            if (want == animating) { if (!want) SetLit(1); return; }
            animating = want;
            if (want) CompositionTarget.Rendering += OnFrame;
            else { CompositionTarget.Rendering -= OnFrame; SetLit(1); }
        }

        void OnFrame(object? sender, EventArgs e) => SetLit(LitAt());

        // MARK: Style

        void ApplyStyle()
        {
            double k = S.TextScale;
            Color fixedColour;
            try { fixedColour = (Color)ColorConverter.ConvertFromString(S.ColourHex); }
            catch { fixedColour = Colors.White; }
            var colour = S.AlbumColours ? (albumColour ?? fixedColour) : fixedColour;
            var brush = new SolidColorBrush(colour);
            var family = new FontFamily(string.IsNullOrWhiteSpace(S.FontFamily) ? "Segoe UI" : S.FontFamily);
            int wi = Math.Clamp(S.FontWeight, 0, Weights.Length - 1);
            var main = Weights[wi];
            var lighter = Weights[Math.Max(0, wi - 1)];

            void Style(TextBlock t, double size, FontWeight w)
            {
                t.FontFamily = family; t.FontSize = size; t.FontWeight = w; t.Foreground = brush;
            }
            Style(prevT, 17 * k, lighter);
            Style(nextT, 17 * k, lighter);
            Style(curT, 30 * k, main);
            Style(kBase, 34 * k, main);
            Style(kLit, 34 * k, main);
            kBase.Foreground = new SolidColorBrush(colour) { Opacity = S.UnsungOpacity };
            Style(noteT, 11, FontWeights.Medium);
            noteT.FontFamily = new FontFamily("Segoe UI");

            bool karaokeMode = S.Mode == DisplayMode.Karaoke;
            prevT.Visibility = curT.Visibility = nextT.Visibility = karaokeMode ? Visibility.Collapsed : Visibility.Visible;
            kBox.Visibility = karaokeMode ? Visibility.Visible : Visibility.Collapsed;

            // No backdrop: the text carries its own shadow so it reads over anything.
            double s = S.ShadowStrength;
            stack.Effect = s <= 0 ? null : new DropShadowEffect
            {
                Color = Colors.Black, Direction = 270, ShadowDepth = 1,
                BlurRadius = 6 * Math.Max(0.5, s), Opacity = Math.Min(1, 0.85 * s)
            };

            double width = S.WindowWidth, height = Math.Round(170 * k);
            bool resized = Math.Abs(Width - width) > 0.5 || Math.Abs(Height - height) > 0.5;
            Width = width; Height = height;
            kBox.MaxWidth = width - 48;
            prevT.MaxWidth = curT.MaxWidth = nextT.MaxWidth = width - 48;

            MeasureKaraoke();
            UpdateAnimating();
            if (resized && hwnd != IntPtr.Zero && S.Placement != Placement.Custom)
                Dispatcher.BeginInvoke(DispatcherPriority.Loaded, () => Place(S.Placement));
        }

        // MARK: Show / hide, lock, position

        public void SetHidden(bool h)
        {
            if (h == hidden) return;
            hidden = h;
            root.BeginAnimation(OpacityProperty, new DoubleAnimation(h ? 0 : 1, TimeSpan.FromMilliseconds(400)));
            UpdateAnimating();
        }

        public void Toggle()
        {
            if (IsVisible) Hide(); else { Show(); KeepOnTop(); }
            UpdateAnimating();
        }

        public void SetUnlocked(bool u)
        {
            Unlocked = u;
            if (hwnd != IntPtr.Zero)
                Native.SetExStyle(hwnd, u ? 0 : Native.WS_EX_TRANSPARENT, u ? Native.WS_EX_TRANSPARENT : 0);
            root.Background = u ? new SolidColorBrush(Color.FromArgb(90, 0, 0, 0)) : Brushes.Transparent;
            if (u) SetHidden(false);
            UpdateNote();
        }

        void OnDrag(object sender, MouseButtonEventArgs e)
        {
            if (!Unlocked) return;
            try { DragMove(); } catch (InvalidOperationException) { return; }
            Native.GetWindowRect(hwnd, out var r);
            S.CustomX = r.Left; S.CustomY = r.Top;
            S.Placement = Placement.Custom;
            S.Commit();
        }

        /// Puts the window at a preset on the screen it's on (or restores the dragged spot).
        public void Place(Placement p)
        {
            if (hwnd == IntPtr.Zero) return;
            Native.GetWindowRect(hwnd, out var r);
            int w = r.Right - r.Left, h = r.Bottom - r.Top;
            if (p == Placement.Custom)
            {
                var centre = new System.Drawing.Point(S.CustomX + w / 2, S.CustomY + h / 2);
                if (Forms.Screen.AllScreens.Any(s => s.WorkingArea.Contains(centre)))
                {
                    MoveTo(S.CustomX, S.CustomY);
                    return;
                }
                p = Placement.BottomCentre; // that monitor is gone
            }
            var screen = r.Left < -5000 ? Forms.Screen.PrimaryScreen! : Forms.Screen.FromHandle(hwnd);
            var wa = screen.WorkingArea;
            int gap = (int)(40 * VisualTreeHelper.GetDpi(this).DpiScaleY);
            int x = wa.Left + (wa.Width - w) / 2;
            int y = p switch
            {
                Placement.TopCentre => wa.Top + gap,
                Placement.DeadCentre => wa.Top + (wa.Height - h) / 2,
                _ => wa.Bottom - h - gap
            };
            MoveTo(x, y);
            if (S.Placement != p) { S.Placement = p; S.Commit(); }
        }

        void MoveTo(int x, int y) =>
            Native.SetWindowPos(hwnd, Native.HWND_TOPMOST, x, y, 0, 0,
                                Native.SWP_NOSIZE | Native.SWP_NOACTIVATE | Native.SWP_NOOWNERZORDER);

        /// Games and other always-on-top windows push themselves forward; take the top spot back.
        public void KeepOnTop()
        {
            if (hwnd == IntPtr.Zero || !IsVisible) return;
            Native.SetWindowPos(hwnd, Native.HWND_TOPMOST, 0, 0, 0, 0,
                                Native.SWP_NOMOVE | Native.SWP_NOSIZE | Native.SWP_NOACTIVATE | Native.SWP_NOOWNERZORDER);
        }
    }
}
