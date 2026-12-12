using System;
using System.IO;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace FloatingLyrics
{
    /// Picks a bright, readable accent colour from album art.
    public static class AlbumColour
    {
        public static Color? From(byte[] data)
        {
            try
            {
                var frame = BitmapDecoder.Create(new MemoryStream(data), BitmapCreateOptions.None, BitmapCacheOption.OnLoad).Frames[0];
                const int side = 32;
                var small = new TransformedBitmap(frame, new ScaleTransform((double)side / frame.PixelWidth, (double)side / frame.PixelHeight));
                var bgra = new FormatConvertedBitmap(small, PixelFormats.Bgra32, null, 0);
                int w = bgra.PixelWidth, h = bgra.PixelHeight;
                var px = new byte[w * h * 4];
                bgra.CopyPixels(px, w * 4, 0);

                // Vote by hue (12 buckets), weighting vivid pixels most; then average the winning bucket.
                var weight = new double[12];
                var sumH = new double[12];
                var sumS = new double[12];
                for (int i = 0; i < px.Length; i += 4)
                {
                    var (hue, s, v) = Hsv(px[i + 2] / 255.0, px[i + 1] / 255.0, px[i] / 255.0);
                    if (s <= 0.2 || v <= 0.2) continue; // skip greys, near-blacks
                    var wt = s * v;
                    int k = Math.Min(11, (int)(hue * 12));
                    weight[k] += wt; sumH[k] += hue * wt; sumS[k] += s * wt;
                }
                int best = 0;
                for (int k = 1; k < 12; k++) if (weight[k] > weight[best]) best = k;
                if (weight[best] <= w * h * 0.02) return null; // mostly grey cover: no accent
                // Lift it so it reads over any background (the text also has a shadow).
                return FromHsv(sumH[best] / weight[best], Math.Min(sumS[best] / weight[best], 0.65), 1);
            }
            catch { return null; }
        }

        static (double h, double s, double v) Hsv(double r, double g, double b)
        {
            double max = Math.Max(r, Math.Max(g, b)), min = Math.Min(r, Math.Min(g, b)), d = max - min;
            double h = 0;
            if (d > 0)
            {
                if (max == r) h = ((g - b) / d) % 6;
                else if (max == g) h = (b - r) / d + 2;
                else h = (r - g) / d + 4;
                h /= 6;
                if (h < 0) h += 1;
            }
            return (h, max == 0 ? 0 : d / max, max);
        }

        static Color FromHsv(double h, double s, double v)
        {
            double c = v * s, x = c * (1 - Math.Abs(h * 6 % 2 - 1)), m = v - c;
            var (r, g, b) = (int)(h * 6) switch
            {
                0 => (c, x, 0.0), 1 => (x, c, 0.0), 2 => (0.0, c, x),
                3 => (0.0, x, c), 4 => (x, 0.0, c), _ => (c, 0.0, x)
            };
            return Color.FromRgb((byte)((r + m) * 255), (byte)((g + m) * 255), (byte)((b + m) * 255));
        }
    }
}
