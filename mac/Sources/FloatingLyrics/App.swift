import AppKit
import SwiftUI
import Combine

// MARK: - Floating window

struct LyricsView: View {
    @ObservedObject var model: LyricsViewModel
    @ObservedObject var settings = Settings.shared
    private var k: CGFloat { settings.textScale }
    private var colour: Color { settings.albumColours ? (model.albumColour ?? settings.colour) : settings.colour }

    var body: some View {
        VStack(spacing: 6) {
            if settings.mode == .karaoke {
                KaraokeText(text: model.current, karaoke: model.karaoke, clock: model.clock,
                            font: settings.font(size: 34 * k), colour: colour, unsung: settings.unsungOpacity)
                    .id(model.current)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            } else {
                Text(model.previous)
                    .font(Font(settings.font(size: 17 * k, lighter: true)))
                    .opacity(0.55)
                Text(model.current)
                    .font(Font(settings.font(size: 30 * k)))
                    .id(model.current)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                Text(model.next)
                    .font(Font(settings.font(size: 17 * k, lighter: true)))
                    .opacity(0.55)
            }
            if model.unlocked {
                Text("Drag to move · Lock in Place from the menu bar")
                    .font(.system(size: 11, weight: .medium))
                    .opacity(0.8)
            } else if !model.note.isEmpty {
                Text(model.note)
                    .font(.system(size: 11, weight: .medium))
                    .opacity(0.6)
            }
        }
        .foregroundStyle(colour)
        .multilineTextAlignment(.center)
        .lineLimit(2)
        .lyricsShadow(settings.shadowStrength)
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 18)
                .fill(Color.black.opacity(model.unlocked ? 0.35 : 0))
        )
        .animation(.easeOut(duration: 0.15), value: model.current)
        .opacity(model.hidden ? 0 : 1)
        .animation(.easeInOut(duration: 0.4), value: model.hidden)
    }
}

extension View {
    /// No backdrop: the text carries its own shadow so it reads over anything.
    /// `strength` 0 removes it, 1 is the default, 1.5 is heavy.
    func lyricsShadow(_ strength: Double) -> some View {
        self
            .shadow(color: .black.opacity(min(1, 0.85 * strength)), radius: 2 * max(0.5, strength), y: 1)
            .shadow(color: .black.opacity(min(1, 0.5 * strength)), radius: 8 * max(0.5, strength))
    }
}

enum PanelPosition: String, CaseIterable {
    case topCentre = "Top Centre"
    case deadCentre = "Dead Centre"
    case bottomCentre = "Bottom Centre"
}

/// One line that fills in left to right as it's sung, redrawn every screen frame.
struct KaraokeText: View {
    let font: NSFont
    let colour: Color
    let unsung: Double
    let text: String
    let karaoke: KaraokeLine?
    let clock: (Date) -> Double
    /// Width of the line up to each character, measured once per line.
    private let edges: [CGFloat]

    init(text: String, karaoke: KaraokeLine?, clock: @escaping (Date) -> Double,
         font: NSFont, colour: Color, unsung: Double) {
        self.font = font
        self.colour = colour
        self.unsung = unsung
        self.text = text
        self.karaoke = karaoke
        self.clock = clock
        var edges: [CGFloat] = [0]
        var prefix = ""
        for ch in text {
            prefix.append(ch)
            edges.append((prefix as NSString).size(withAttributes: [.font: font]).width)
        }
        self.edges = edges
    }

    /// Lit share of the line's width (0…1) at a moment.
    private func lit(at date: Date) -> CGFloat {
        guard let karaoke, let total = edges.last, total > 0 else { return 1 }
        let chars = min(Double(edges.count - 1), max(0, karaoke.sung(at: clock(date))))
        let i = Int(chars)
        let x = i + 1 < edges.count
            ? edges[i] + (edges[i + 1] - edges[i]) * CGFloat(chars - Double(i))
            : total
        return x / total
    }

    var body: some View {
        TimelineView(.animation(paused: karaoke == nil)) { ctx in
            let f = lit(at: ctx.date)
            let feather = 12 / max(1, edges.last ?? 1) // soft 12pt leading edge
            ZStack {
                line.foregroundStyle(colour.opacity(unsung))
                line.foregroundStyle(colour)
                    .mask(LinearGradient(stops: [
                        .init(color: .white, location: max(0, f - feather)),
                        .init(color: .clear, location: min(1, max(f, feather)))
                    ], startPoint: .leading, endPoint: .trailing))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5) // long lines shrink rather than wrap, so the sweep stays true
            .compositingGroup()
        }
    }

    private var line: Text {
        Text(text).font(Font(font))
    }
}

final class LyricsPanel: NSPanel {
    /// Gap from the menu bar (top) or Dock (bottom).
    private let edgeGap: CGFloat = 40

    /// The screen the lyrics are on, falling back to the main screen.
    private var currentScreen: NSRect {
        (screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func origin(for p: PanelPosition) -> NSPoint {
        let v = currentScreen, s = frame.size
        let x = (v.midX - s.width / 2).rounded()
        switch p {
        case .topCentre: return NSPoint(x: x, y: v.maxY - s.height - edgeGap)
        case .deadCentre: return NSPoint(x: x, y: (v.midY - s.height / 2).rounded())
        case .bottomCentre: return NSPoint(x: x, y: v.minY + edgeGap)
        }
    }

    /// Base height at 100% text; grows with the text size.
    static func size(width: Double, scale: Double) -> NSSize {
        NSSize(width: width, height: (170 * scale).rounded())
    }

    /// Resize around the current centre, staying on a preset if it was on one.
    func resize(to size: NSSize) {
        guard size != frame.size else { return }
        let preset = position
        let f = NSRect(x: (frame.midX - size.width / 2).rounded(), y: frame.minY, width: size.width, height: size.height)
        setFrame(f, display: true)
        if let preset { move(to: preset) }
    }

    func move(to p: PanelPosition) {
        setFrameOrigin(origin(for: p)) // the autosave remembers it for next launch
    }

    /// The preset the window currently sits at, or nil after a custom drag.
    var position: PanelPosition? {
        PanelPosition.allCases.first {
            let o = origin(for: $0)
            return abs(o.x - frame.minX) < 2 && abs(o.y - frame.minY) < 2
        }
    }

    init(model: LyricsViewModel) {
        let size = Self.size(width: Settings.shared.windowWidth, scale: Settings.shared.textScale)
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = NSPoint(x: screen.midX - size.width / 2, y: screen.minY + 40)
        super.init(contentRect: NSRect(origin: origin, size: size),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true // click-through while locked
        setFrameAutosaveName("FloatingLyricsPanel")
        contentView = NSHostingView(rootView: LyricsView(model: model))
        resize(to: size) // the autosaved frame may be from an older size
    }

    override var canBecomeKey: Bool { false }

    /// Games in exclusive full screen (e.g. League of Legends) capture the display and sit at
    /// the "shielding" level, above every normal window. While one does, float just above it;
    /// otherwise stay at the normal floating level, below system alerts and dialogs.
    func updateLevel() {
        let shield = Int(CGShieldingWindowLevel())
        let captured = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? [])
            .contains { w in
                (w[kCGWindowOwnerPID as String] as? pid_t) != getpid() &&
                (w[kCGWindowLayer as String] as? Int ?? 0) >= shield
            }
        let want: NSWindow.Level = captured ? NSWindow.Level(rawValue: shield + 1) : .statusBar
        if level != want {
            level = want
            if isVisible { orderFrontRegardless() }
        }
    }

    /// SwiftUI's inner views refuse "move window by background", so while unlocked
    /// any press anywhere in the panel starts a window drag directly.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown && !ignoresMouseEvents {
            performDrag(with: event)
            return
        }
        super.sendEvent(event)
    }
}

// MARK: - Menu bar

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let controller = LyricsController()
    private var panel: LyricsPanel!
    private var statusItem: NSStatusItem!
    private let trackItem = NSMenuItem(title: "Nothing playing", action: nil, keyEquivalent: "")
    private let showItem = NSMenuItem(title: "Show Lyrics", action: #selector(toggleShown), keyEquivalent: "l")
    private let lockItem = NSMenuItem(title: "Unlock to Move", action: #selector(toggleLock), keyEquivalent: "m")
    private let timingItem = NSMenuItem(title: "Timing: as published", action: nil, keyEquivalent: "")
    private let earlierItem = NSMenuItem(title: "Show Lyrics Earlier (0.25s)", action: #selector(earlier), keyEquivalent: "[")
    private let laterItem = NSMenuItem(title: "Show Lyrics Later (0.25s)", action: #selector(later), keyEquivalent: "]")
    private let resetItem = NSMenuItem(title: "Reset Timing", action: #selector(resetTiming), keyEquivalent: "0")
    private let positionMenu = NSMenu(title: "Position")
    private let styleMenu = NSMenu(title: "Style")
    private let settingsWindow = AppWindow(title: "Floating Lyrics Settings") { _ in AnyView(SettingsView()) }
    private lazy var welcomeWindow = AppWindow(title: "Welcome to Floating Lyrics") { [weak self] close in
        AnyView(WelcomeView(openSettings: { self?.openSettings() }, close: close))
    }
    private let hotKey = GlobalHotKey()
    private let songCard = SongCard()
    private var cover: NSImage?
    private let launchedAt = Date()
    private var subscriptions = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ note: Notification) {
        panel = LyricsPanel(model: controller.model)
        panel.orderFrontRegardless()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "quote.bubble", accessibilityDescription: "Floating Lyrics")

        let menu = NSMenu()
        menu.autoenablesItems = false
        trackItem.isEnabled = false
        menu.addItem(trackItem)
        menu.addItem(.separator())
        showItem.target = self
        showItem.state = .on
        lockItem.target = self
        menu.addItem(showItem)
        menu.addItem(lockItem)
        let styleItem = NSMenuItem(title: "Style", action: nil, keyEquivalent: "")
        for m in DisplayMode.allCases {
            let item = NSMenuItem(title: m.rawValue, action: #selector(chooseStyle(_:)), keyEquivalent: m == .karaoke ? "k" : "t")
            item.target = self
            item.representedObject = m.rawValue
            styleMenu.addItem(item)
        }
        styleItem.submenu = styleMenu
        menu.addItem(styleItem)
        let positionItem = NSMenuItem(title: "Position", action: nil, keyEquivalent: "")
        for (i, p) in PanelPosition.allCases.enumerated() {
            let item = NSMenuItem(title: p.rawValue, action: #selector(choosePosition(_:)), keyEquivalent: "\(i + 1)")
            item.target = self
            item.representedObject = p.rawValue
            positionMenu.addItem(item)
        }
        positionItem.submenu = positionMenu
        menu.addItem(positionItem)
        menu.addItem(.separator())
        timingItem.isEnabled = false
        for item in [earlierItem, laterItem, resetItem] { item.target = self }
        for item in [timingItem, earlierItem, laterItem, resetItem] { menu.addItem(item) }
        menu.addItem(.separator())
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        let welcomeItem = NSMenuItem(title: "Welcome Guide…", action: #selector(openWelcome), keyEquivalent: "")
        welcomeItem.target = self
        menu.addItem(welcomeItem)
        menu.addItem(NSMenuItem(title: "Quit Floating Lyrics", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        menu.delegate = self
        statusItem.menu = menu

        controller.onTrackChange = { [weak self] t in
            self?.trackItem.title = t.map { "\($0.name) · \($0.artist)" } ?? "Nothing playing"
            self?.songChanged()
        }
        controller.onArtwork = { [weak self] data in
            self?.cover = NSImage(data: data)
            self?.songCard.setCover(self?.cover)
        }
        controller.onOffsetChange = { [weak self] o in
            let ms = String(format: "%.2fs", abs(o))
            self?.timingItem.title = o == 0 ? "Timing: as published (this song)"
                : "Timing: \(ms) \(o > 0 ? "earlier" : "later") (this song)"
            self?.resetItem.isEnabled = o != 0
        }
        // Live-apply settings.
        let settings = Settings.shared
        settings.$windowWidth.combineLatest(settings.$textScale)
            .sink { [weak self] w, k in self?.panel.resize(to: LyricsPanel.size(width: w, scale: k)) }
            .store(in: &subscriptions)
        GlobalHotKey.action = { [weak self] in self?.toggleShown() }
        settings.$hotkey
            .sink { [weak self] choice in
                self?.hotKey.set(choice)
                self?.showItem.title = choice == .off ? "Show Lyrics" : "Show Lyrics (\(choice.rawValue) anywhere)"
            }
            .store(in: &subscriptions)

        // Turning the card on shows it straight away; turning it off removes it.
        settings.$songCard.dropFirst()
            .sink { [weak self] on in if on { self?.showSongCard(announce: true) } else { self?.songCard.hide() } }
            .store(in: &subscriptions)

        controller.start()
        panel.updateLevel()
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.panel.updateLevel() }

        if !UserDefaults.standard.bool(forKey: "welcomeShown") {
            UserDefaults.standard.set(true, forKey: "welcomeShown")
            welcomeWindow.show()
        }
    }

    private func songChanged() {
        cover = nil
        guard Settings.shared.songCard else { return }
        // Straight to its corner for the song already on at launch, while paused, or behind a full-screen app.
        showSongCard(announce: controller.isPlaying && !FullScreen.isActive
                     && Date().timeIntervalSince(launchedAt) > 2)
    }

    private func showSongCard(announce: Bool) {
        guard let t = controller.track, !controller.isAd else { songCard.hide(); return }
        songCard.show(title: t.name, artist: t.artist, cover: cover,
                      on: statusItem.button?.window?.screen, announce: announce)
    }

    @objc private func openSettings() { settingsWindow.show() }
    @objc private func openWelcome() { welcomeWindow.show() }

    @objc private func toggleShown() {
        if panel.isVisible { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
        showItem.state = panel.isVisible ? .on : .off
    }

    @objc private func chooseStyle(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let m = DisplayMode(rawValue: raw) else { return }
        Settings.shared.mode = m
    }

    @objc private func choosePosition(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let p = PanelPosition(rawValue: raw) else { return }
        panel.move(to: p)
    }

    /// Tick the preset the window is at (none after a custom drag).
    func menuNeedsUpdate(_ menu: NSMenu) {
        for item in styleMenu.items {
            item.state = (item.representedObject as? String) == Settings.shared.mode.rawValue ? .on : .off
        }
        let current = panel.position
        for item in positionMenu.items {
            item.state = (item.representedObject as? String) == current?.rawValue ? .on : .off
        }
    }

    @objc private func earlier() { controller.nudge(by: 0.25) }
    @objc private func later() { controller.nudge(by: -0.25) }
    @objc private func resetTiming() { controller.resetOffset() }

    @objc private func toggleLock() {
        let unlock = panel.ignoresMouseEvents
        panel.ignoresMouseEvents = !unlock
        controller.model.unlocked = unlock
        lockItem.title = unlock ? "Lock in Place" : "Unlock to Move"
    }
}
