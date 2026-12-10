// Draws the app icon and writes Resources/AppIcon.icns.
// Run from the project folder: swift tools/make-icon.swift
import AppKit

func draw(_ px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024

    // macOS icon grid: 824pt rounded square centred on a 1024 canvas.
    let tile = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let shape = NSBezierPath(roundedRect: tile, xRadius: 185 * s, yRadius: 185 * s)
    NSGraphicsContext.saveGraphicsState()
    let drop = NSShadow()
    drop.shadowColor = NSColor.black.withAlphaComponent(0.3)
    drop.shadowBlurRadius = 24 * s
    drop.shadowOffset = NSSize(width: 0, height: -10 * s)
    drop.set()
    NSColor.black.setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [
        NSColor(srgbRed: 0.20, green: 0.10, blue: 0.42, alpha: 1),
        NSColor(srgbRed: 0.62, green: 0.16, blue: 0.55, alpha: 1),
        NSColor(srgbRed: 0.98, green: 0.47, blue: 0.36, alpha: 1)
    ])!.draw(in: shape, angle: -60)

    // Three lyric lines; the middle one is half sung, like the Karaoke style.
    func pill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor) {
        c.setFill()
        NSBezierPath(roundedRect: NSRect(x: x * s, y: y * s, width: w * s, height: h * s),
                     xRadius: h * s / 2, yRadius: h * s / 2).fill()
    }
    let faint = NSColor.white.withAlphaComponent(0.4)
    pill(292, 640, 440, 56, faint)                        // previous line
    pill(222, 476, 580, 84, NSColor.white.withAlphaComponent(0.45)) // current line, unsung
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(rect: NSRect(x: 222 * s, y: 460 * s, width: 330 * s, height: 120 * s)).addClip()
    pill(222, 476, 580, 84, .white)                       // current line, sung part
    NSGraphicsContext.restoreGraphicsState()
    pill(332, 340, 360, 56, faint)                        // next line

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconset)
try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! draw(base * scale).representation(using: .png, properties: [:])!
            .write(to: iconset.appendingPathComponent(name))
    }
}
try! draw(1024).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "Resources/AppIcon.png"))
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try! p.run(); p.waitUntilExit()
print(p.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns" : "iconutil failed")
