import AppKit
import SwiftUI

/// What the song card shows.
final class SongCardModel: ObservableObject {
    @Published var title = ""
    @Published var artist = ""
    @Published var cover: NSImage?
}

private struct SongCardView: View {
    @ObservedObject var model: SongCardModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 11) {
            Group {
                if let cover = model.cover {
                    Image(nsImage: cover).resizable().scaledToFill()
                } else {
                    Color.primary.opacity(0.1)
                        .overlay(Image(systemName: "music.note").font(.system(size: 18)).foregroundStyle(.secondary))
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(model.title).font(.system(size: 13, weight: .semibold))
                if !model.artist.isEmpty {
                    Text(model.artist).font(.system(size: 12)).opacity(0.75)
                }
            }
            .lineLimit(1)
            .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: SongCard.size.width, height: SongCard.size.height)
        // Glass takes on what's behind it. Lean it towards the mode, so white text still reads
        // over a white page and black text over a dark wallpaper.
        .background(scheme == .dark ? Color.black.opacity(0.45) : Color.white.opacity(0.45),
                    in: RoundedRectangle(cornerRadius: SongCard.corner, style: .continuous))
    }
}

/// A small card with the current song. A new song pops in at the top centre, then the card
/// fades over to its home in the bottom left corner and rests there until the next one.
/// It never takes clicks or focus.
final class SongCard {
    static let size = NSSize(width: 270, height: 64)
    static let corner: CGFloat = 12
    /// Clear space around the card inside its window, so the glass's own shadow isn't cut off.
    private static let margin: CGFloat = 28
    private static var windowSize: NSSize { NSSize(width: size.width + margin * 2, height: size.height + margin * 2) }
    /// Time at the top centre before heading home.
    private static let stay: TimeInterval = 3
    /// Space from the screen's edges (and the Dock) at home.
    private static let homeGap: CGFloat = 16
    private static let drop: CGFloat = 8
    /// Space between the menu bar and the card.
    private static let gap: CGFloat = 8

    private let model = SongCardModel()
    private let panel: NSPanel
    private enum Place { case hidden, top, home }
    private var place = Place.hidden
    private var screen: NSScreen?
    private var stayTimer: Timer?
    private var cover: NSImage?
    /// The previous song is still fading out, so the new one isn't on the card yet.
    private var swapping = false
    /// Goes up with every new move, so the end of an interrupted one does nothing.
    private var move = 0
    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    init() {
        panel = NSPanel(contentRect: NSRect(origin: .zero, size: Self.windowSize),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0

        let root = NSView(frame: NSRect(origin: .zero, size: Self.windowSize))
        let card = NSRect(x: Self.margin, y: Self.margin, width: Self.size.width, height: Self.size.height)
        let host = NSHostingView(rootView: SongCardView(model: model))
        host.frame = NSRect(origin: .zero, size: Self.size)
        // Both backgrounds follow the system's light and dark mode, including Auto.
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: card)
            glass.cornerRadius = Self.corner
            glass.contentView = host
            root.addSubview(glass)
            panel.hasShadow = false // Liquid Glass brings its own
        } else {
            let back = Self.frosted(frame: card)
            back.addSubview(host)
            root.addSubview(back)
            panel.hasShadow = true
        }
        panel.contentView = root

        // Keep to the corner when the Dock or displays change.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            guard let self, self.place == .home else { return }
            self.jump(to: self.home)
        }
    }

    /// The popover look, for macOS versions before Liquid Glass.
    private static func frosted(frame: NSRect) -> NSView {
        let back = NSVisualEffectView(frame: frame)
        back.material = .popover
        back.blendingMode = .behindWindow
        back.state = .active
        let r = corner
        let mask = NSImage(size: NSSize(width: r * 2 + 1, height: r * 2 + 1), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        mask.resizingMode = .stretch
        back.maskImage = mask
        return back
    }

    /// `announce` pops in at the top centre first; otherwise the card goes straight to its corner.
    func show(title: String, artist: String, cover: NSImage?, on screen: NSScreen?, announce: Bool) {
        self.screen = screen
        self.cover = cover
        let fill = { [self] in
            swapping = false
            model.title = title
            model.artist = artist
            model.cover = self.cover // may have arrived while the old song faded out
        }
        guard announce else {
            fill()
            if place != .home { appear(at: home, from: home, as: .home) }
            return
        }
        if place == .top { // skipping songs: keep the one card up and restart its time
            fill()
            startStay()
            return
        }
        // Slip out of the corner, then pop in at the top.
        swapping = true
        fade(to: 0, over: place == .home ? 0.15 : 0) { [weak self] in
            guard let self else { return }
            fill()
            self.appear(at: self.top, from: NSPoint(x: self.top.x, y: self.top.y + Self.drop), as: .top)
            self.startStay()
        }
        place = .top
    }

    /// The cover arrives a moment after the title.
    func setCover(_ image: NSImage?) {
        cover = image
        if !swapping { model.cover = image }
    }

    func hide() {
        stayTimer?.invalidate()
        guard place != .hidden else { return }
        place = .hidden
        fade(to: 0, over: 0.3) { [weak self] in self?.panel.orderOut(nil) }
    }

    private func startStay() {
        stayTimer?.invalidate()
        stayTimer = Timer.scheduledTimer(withTimeInterval: Self.stay, repeats: false) { [weak self] _ in self?.goHome() }
    }

    /// Fades out at the top and back in at the corner.
    private func goHome() {
        guard place == .top else { return }
        place = .home
        fade(to: 0, over: 0.3) { [weak self] in
            guard let self else { return }
            self.appear(at: self.home, from: self.home, as: .home)
        }
    }

    private func appear(at end: NSPoint, from start: NSPoint, as place: Place) {
        move += 1
        self.place = place
        jump(to: reduceMotion ? end : start)
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.3
            c.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(NSRect(origin: end, size: Self.windowSize), display: true)
        }
    }

    private func fade(to alpha: CGFloat, over duration: TimeInterval, then done: @escaping () -> Void) {
        move += 1
        let mine = move
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = duration
            panel.animator().alphaValue = alpha
        }, completionHandler: { [weak self] in
            if self?.move == mine { done() }
        })
    }

    /// Moves at once, ending any move under way.
    private func jump(to p: NSPoint) {
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0
            panel.animator().setFrame(NSRect(origin: p, size: Self.windowSize), display: true)
        }
    }

    // MARK: Places, on the screen whose menu bar has the icon

    private var area: NSRect { (screen ?? NSScreen.main)?.visibleFrame ?? .zero }

    /// Top centre, just below the menu bar.
    private var top: NSPoint {
        NSPoint(x: (area.midX - Self.windowSize.width / 2).rounded(),
                y: area.maxY - Self.gap - Self.size.height - Self.margin)
    }

    /// Bottom left corner, clear of the Dock.
    private var home: NSPoint {
        NSPoint(x: area.minX + Self.homeGap - Self.margin, y: area.minY + Self.homeGap - Self.margin)
    }
}
