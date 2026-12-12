using System;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;

namespace FloatingLyrics
{
    /// Settings, applied live to the lyrics on screen as you change them.
    public sealed class SettingsWindow : Window
    {
        static Settings S => Settings.Shared;
        static readonly Brush Page = new SolidColorBrush(Color.FromRgb(0xF3, 0xF3, 0xF5));
        static readonly Brush Muted = new SolidColorBrush(Color.FromRgb(0x6B, 0x6B, 0x75));

        static readonly (string Name, string Hex)[] Swatches =
        {
            ("White", "#FFFFFF"), ("Warm", "#FFE6B3"), ("Rose", "#FFB3C7"),
            ("Sky", "#9FD8FF"), ("Mint", "#A8F0C6"), ("Lemon", "#FFF59D")
        };

        readonly StackPanel body = new() { Margin = new Thickness(20, 16, 20, 20) };

        public SettingsWindow()
        {
            Title = "Floating Lyrics Settings";
            Width = 500; Height = 680;
            MinWidth = 440; MinHeight = 400;
            Background = Page;
            FontFamily = new FontFamily("Segoe UI");
            FontSize = 13;
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            Icon = Shell.WindowIcon();
            Content = new ScrollViewer { Content = body, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
            Build();
        }

        void Build()
        {
            body.Children.Clear();

            var look = Section("Appearance");
            Row(look, "Style", Combo(new[] { "Three Lines", "Karaoke" }, (int)S.Mode, i => S.Mode = (DisplayMode)i));
            var fonts = Fonts.SystemFontFamilies.Select(f => f.Source).Distinct().OrderBy(n => n).ToArray();
            Row(look, "Font", Combo(fonts, Math.Max(0, Array.IndexOf(fonts, S.FontFamily)), i => S.FontFamily = fonts[i]));
            Row(look, "Weight", Combo(LyricsWindow.WeightNames, S.FontWeight, i => S.FontWeight = i));
            Row(look, "Text size", SliderRow(0.6, 2, S.TextScale, v => S.TextScale = v, v => $"{v * 100:0}%"));
            Row(look, "Window width", SliderRow(500, 1800, S.WindowWidth, v => S.WindowWidth = Math.Round(v), v => $"{v:0}"));
            Row(look, "Colour", ColourPicker());
            Row(look, "", Check("Use the album cover's colour", S.AlbumColours, b => S.AlbumColours = b));
            Row(look, "Text shadow", SliderRow(0, 1.5, S.ShadowStrength, v => S.ShadowStrength = v,
                v => v < 0.05 ? "None" : $"{v * 100:0}%"));

            var kar = Section("Karaoke");
            Row(kar, "Unsung brightness", SliderRow(0.2, 0.9, S.UnsungOpacity, v => S.UnsungOpacity = v, v => $"{v * 100:0}%"));
            Row(kar, "Highlight pace", SliderRow(0.5, 2, S.KaraokePace, v => S.KaraokePace = v, v => $"{v:0.00}×"));
            Hint(kar, "Most lyrics only mark when each line starts, so the fill speed is estimated. " +
                      "Raise the pace if the highlight trails the singer.");

            var timing = Section("Timing");
            Row(timing, "Three Lines lead-in", SliderRow(0, 1.5, S.ThreeLinesLead, v => S.ThreeLinesLead = v, v => $"{v:0.00}s"));
            Hint(timing, "How early each line appears, so you can read it before it's sung. " +
                         "To fix one song, use Show Lyrics Earlier / Later in the tray menu.");

            var general = Section("General");
            Row(general, "Show / hide shortcut", Combo(
                Enum.GetValues<HotkeyChoice>().Select(Shell.HotkeyLabel).ToArray(), (int)S.Hotkey, i => S.Hotkey = (HotkeyChoice)i));
            Row(general, "Hide lyrics", Check("When music is paused", S.HideWhenPaused, b => S.HideWhenPaused = b));
            Row(general, "", Check("When a song has no lyrics", S.HideWhenNoLyrics, b => S.HideWhenNoLyrics = b));
            Row(general, "", Check("Start with Windows", Startup.Enabled, b => Startup.Enabled = b, commit: false));

            var reset = new Button { Content = "Reset appearance", Padding = new Thickness(14, 6, 14, 6), HorizontalAlignment = HorizontalAlignment.Left };
            reset.Click += (_, _) => { S.ResetLook(); Build(); };
            body.Children.Add(reset);
        }

        StackPanel Section(string title)
        {
            body.Children.Add(new TextBlock
            {
                Text = title, FontSize = 15, FontWeight = FontWeights.SemiBold,
                Margin = new Thickness(2, body.Children.Count == 0 ? 0 : 6, 0, 8)
            });
            var panel = new StackPanel();
            body.Children.Add(new Border
            {
                Background = Brushes.White, CornerRadius = new CornerRadius(10),
                Padding = new Thickness(14, 10, 14, 10), Margin = new Thickness(0, 0, 0, 14), Child = panel
            });
            return panel;
        }

        static void Row(Panel parent, string label, UIElement control)
        {
            var g = new Grid { Margin = new Thickness(0, 4, 0, 4) };
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(150) });
            g.ColumnDefinitions.Add(new ColumnDefinition());
            var l = new TextBlock { Text = label, VerticalAlignment = VerticalAlignment.Center };
            g.Children.Add(l);
            Grid.SetColumn(control, 1);
            g.Children.Add(control);
            parent.Children.Add(g);
        }

        static void Hint(Panel parent, string text) =>
            parent.Children.Add(new TextBlock
            {
                Text = text, Foreground = Muted, FontSize = 12, TextWrapping = TextWrapping.Wrap,
                Margin = new Thickness(0, 4, 0, 2)
            });

        static ComboBox Combo(string[] items, int selected, Action<int> set)
        {
            var c = new ComboBox { ItemsSource = items, SelectedIndex = selected, Padding = new Thickness(6, 4, 6, 4) };
            c.SelectionChanged += (_, _) => { if (c.SelectedIndex >= 0) { set(c.SelectedIndex); S.Commit(); } };
            return c;
        }

        static UIElement SliderRow(double min, double max, double value, Action<double> set, Func<double, string> format)
        {
            var g = new Grid();
            g.ColumnDefinitions.Add(new ColumnDefinition());
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(56) });
            var label = new TextBlock
            {
                Text = format(value), Foreground = Muted, VerticalAlignment = VerticalAlignment.Center,
                TextAlignment = TextAlignment.Right
            };
            var s = new Slider { Minimum = min, Maximum = max, Value = Math.Clamp(value, min, max), VerticalAlignment = VerticalAlignment.Center };
            s.ValueChanged += (_, e) => { set(e.NewValue); label.Text = format(e.NewValue); S.Commit(); };
            g.Children.Add(s);
            Grid.SetColumn(label, 1);
            g.Children.Add(label);
            return g;
        }

        static CheckBox Check(string text, bool value, Action<bool> set, bool commit = true)
        {
            var c = new CheckBox { Content = text, IsChecked = value, VerticalAlignment = VerticalAlignment.Center };
            c.Click += (_, _) => { set(c.IsChecked == true); if (commit) S.Commit(); };
            return c;
        }

        UIElement ColourPicker()
        {
            var row = new WrapPanel();
            foreach (var (name, hex) in Swatches)
            {
                var colour = (Color)ColorConverter.ConvertFromString(hex);
                bool selected = string.Equals(S.ColourHex, hex, StringComparison.OrdinalIgnoreCase);
                var b = new ToggleButton
                {
                    Width = 26, Height = 26, Margin = new Thickness(0, 0, 8, 0), ToolTip = name,
                    IsChecked = selected, Cursor = System.Windows.Input.Cursors.Hand,
                    Template = SwatchTemplate(colour)
                };
                b.Click += (_, _) => { S.ColourHex = hex; S.Commit(); Build(); };
                row.Children.Add(b);
            }
            return row;
        }

        /// A filled circle; the chosen one gets a dark ring.
        static ControlTemplate SwatchTemplate(Color c)
        {
            var t = new ControlTemplate(typeof(ToggleButton));
            var ring = new FrameworkElementFactory(typeof(Border));
            ring.SetValue(Border.CornerRadiusProperty, new CornerRadius(13));
            ring.SetValue(Border.PaddingProperty, new Thickness(3));
            ring.SetValue(Border.BackgroundProperty, Brushes.Transparent);
            ring.Name = "ring";
            var dot = new FrameworkElementFactory(typeof(Border));
            dot.SetValue(Border.CornerRadiusProperty, new CornerRadius(10));
            dot.SetValue(Border.BackgroundProperty, new SolidColorBrush(c));
            ring.AppendChild(dot);
            t.VisualTree = ring;
            var trig = new Trigger { Property = ToggleButton.IsCheckedProperty, Value = true };
            trig.Setters.Add(new Setter(Border.BackgroundProperty, new SolidColorBrush(Color.FromRgb(0x2B, 0x2B, 0x33)), "ring"));
            t.Triggers.Add(trig);
            // Light swatches vanish on white; give each dot a faint fill ring.
            var fill = new Trigger { Property = ToggleButton.IsCheckedProperty, Value = false };
            fill.Setters.Add(new Setter(Border.BackgroundProperty, new SolidColorBrush(Color.FromRgb(0xDD, 0xDD, 0xE2)), "ring"));
            t.Triggers.Add(fill);
            return t;
        }
    }

    /// First-launch guide.
    public sealed class WelcomeWindow : Window
    {
        public WelcomeWindow(Action openSettings, HotkeyChoice hotkey)
        {
            Title = "Welcome to Floating Lyrics";
            Width = 460; SizeToContent = SizeToContent.Height;
            ResizeMode = ResizeMode.NoResize;
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            Background = new SolidColorBrush(Color.FromRgb(0xF3, 0xF3, 0xF5));
            FontFamily = new FontFamily("Segoe UI");
            FontSize = 13;
            Icon = Shell.WindowIcon();

            var p = new StackPanel { Margin = new Thickness(24) };
            p.Children.Add(new TextBlock { Text = "Floating Lyrics", FontSize = 22, FontWeight = FontWeights.SemiBold });
            p.Children.Add(new TextBlock
            {
                Text = "Synced lyrics on top of everything for whatever's playing in Spotify or Apple Music.",
                TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 4, 0, 16)
            });
            var key = hotkey == HotkeyChoice.Off ? "the tray menu" : Shell.HotkeyLabel(hotkey);
            foreach (var (title, text) in new[]
                     {
                         ("Find it in the tray", "Right-click the icon near the clock for every option. If you can't see it, click the ^ arrow, then drag it out so it stays visible."),
                         ("Show or hide", $"Press {key} from any app, or left-click the tray icon."),
                         ("Gaming", "Set your game to Borderless (League of Legends: Settings › Video › Window Mode › Borderless). Exclusive Fullscreen can't show any overlay on top."),
                         ("Privacy", "To find lyrics, the song's title, artist, album and length are sent to lrclib.net. Nothing else leaves your PC.")
                     })
            {
                var card = new StackPanel();
                card.Children.Add(new TextBlock { Text = title, FontWeight = FontWeights.SemiBold });
                card.Children.Add(new TextBlock { Text = text, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 2, 0, 0) });
                p.Children.Add(new Border
                {
                    Background = Brushes.White, CornerRadius = new CornerRadius(10),
                    Padding = new Thickness(14, 10, 14, 10), Margin = new Thickness(0, 0, 0, 10), Child = card
                });
            }
            var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 6, 0, 0) };
            var settings = new Button { Content = "Open Settings", Padding = new Thickness(14, 6, 14, 6), Margin = new Thickness(0, 0, 8, 0) };
            settings.Click += (_, _) => { openSettings(); Close(); };
            var done = new Button { Content = "Got it", Padding = new Thickness(18, 6, 18, 6), IsDefault = true };
            done.Click += (_, _) => Close();
            buttons.Children.Add(settings);
            buttons.Children.Add(done);
            p.Children.Add(buttons);
            Content = p;
        }
    }
}
