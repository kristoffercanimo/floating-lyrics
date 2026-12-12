import AppKit
import SwiftUI

/// Picks a bright, readable accent colour from album art.
enum AlbumColour {
    static func from(_ data: Data) -> Color? {
        guard let image = NSImage(data: data),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let ctx = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8,
                                  bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))

        // Vote by hue (12 buckets), weighting vivid pixels most; then average the winning bucket.
        var weight = [Double](repeating: 0, count: 12)
        var sums = [(h: Double, s: Double, b: Double)](repeating: (0, 0, 0), count: 12)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let c = NSColor(srgbRed: CGFloat(pixels[i]) / 255, green: CGFloat(pixels[i + 1]) / 255,
                            blue: CGFloat(pixels[i + 2]) / 255, alpha: 1)
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0
            c.getHue(&h, saturation: &s, brightness: &b, alpha: nil)
            guard s > 0.2, b > 0.2 else { continue } // skip greys, near-blacks
            let w = Double(s * b)
            let k = min(11, Int(h * 12))
            weight[k] += w
            sums[k].h += Double(h) * w; sums[k].s += Double(s) * w; sums[k].b += Double(b) * w
        }
        guard let k = weight.indices.max(by: { weight[$0] < weight[$1] }),
              weight[k] > Double(side * side) * 0.02 else { return nil } // mostly grey cover: no accent
        let h = sums[k].h / weight[k], s = sums[k].s / weight[k]
        // Lift it so it reads over any background (the text also has a shadow).
        return Color(hue: h, saturation: min(s, 0.65), brightness: 1)
    }
}
