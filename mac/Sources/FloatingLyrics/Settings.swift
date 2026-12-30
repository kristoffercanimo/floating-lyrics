import AppKit
import SwiftUI
import Carbon.HIToolbox
import ServiceManagement

// MARK: - Saved settings

enum HotkeyChoice: String, CaseIterable, Identifiable {
    case off = "Off"
    case optCmdL = "⌥⌘L"
    case ctrlOptL = "⌃⌥L"
    case ctrlCmdL = "⌃⌘L"
    var id: String { rawValue }

    var combo: (key: UInt32, modifiers: UInt32)? {
        let l = UInt32(kVK_ANSI_L)
        switch self {
        case .off: return nil
        case .optCmdL: return (l, UInt32(optionKey | cmdKey))
        case .ctrlOptL: return (l, UInt32(controlKey | optionKey))
        case .ctrlCmdL: return (l, UInt32(controlKey | cmdKey))
        }
    }
}

/// Everything the Settings window changes, saved in UserDefaults as it changes.
final class Settings: ObservableObject {
    static let shared = Settings()
    private let d = UserDefaults.standard

    static let defaults: [String: Any] = [
        "textScale": 1.0, "unsungOpacity": 0.6, "threeLinesLead": 0.6,
        "windowWidth": 900.0, "hotkey": HotkeyChoice.optCmdL.rawValue,
        "colour": [1.0, 1.0, 1.0, 1.0],
        "karaokePace": 1.0, "albumColours": false,
        "fontFamily": "system-rounded", "fontWeight": 3,
        "displayMode": DisplayMode.threeLines.rawValue, "shadowStrength": 1.0,
        "hideWhenPaused": false, "hideWhenNoLyrics": false, "hideInFullScreen": false,
        "songCard": true
    ]

    @Published var textScale: Double { didSet { d.set(textScale, forKey: "textScale") } }
    @Published var unsungOpacity: Double { didSet { d.set(unsungOpacity, forKey: "unsungOpacity") } }
    @Published var threeLinesLead: Double { didSet { d.set(threeLinesLead, forKey: "threeLinesLead") } }
    @Published var windowWidth: Double { didSet { d.set(windowWidth, forKey: "windowWidth") } }
    /// Karaoke fill speed when lyrics lack word timings: 1 = normal, 2 = twice as fast.
    @Published var karaokePace: Double { didSet { d.set(karaokePace, forKey: "karaokePace") } }
    /// Colour the lyrics from the album cover instead of the fixed colour.
    @Published var albumColours: Bool { didSet { d.set(albumColours, forKey: "albumColours") } }
    /// "system-rounded" etc., or an installed family name.
    @Published var fontFamily: String { didSet { d.set(fontFamily, forKey: "fontFamily") } }
    /// Index into LyricsFont.weights (3 = Bold) for the main line.
    @Published var fontWeight: Int { didSet { d.set(fontWeight, forKey: "fontWeight") } }
    @Published var mode: DisplayMode { didSet { d.set(mode.rawValue, forKey: "displayMode") } }
    /// Multiplies the text shadow: 0 = none, 1 = default, 1.5 = heavy.
    @Published var shadowStrength: Double { didSet { d.set(shadowStrength, forKey: "shadowStrength") } }
    @Published var hideWhenPaused: Bool { didSet { d.set(hideWhenPaused, forKey: "hideWhenPaused") } }
    @Published var hideWhenNoLyrics: Bool { didSet { d.set(hideWhenNoLyrics, forKey: "hideWhenNoLyrics") } }
    @Published var hideInFullScreen: Bool { didSet { d.set(hideInFullScreen, forKey: "hideInFullScreen") } }
    /// Show the current song on a card: top centre when it changes, then the bottom left corner.
    @Published var songCard: Bool { didSet { d.set(songCard, forKey: "songCard") } }
    @Published var hotkey: HotkeyChoice { didSet { d.set(hotkey.rawValue, forKey: "hotkey") } }
    @Published var colour: Color {
        didSet {
            let c = NSColor(colour).usingColorSpace(.sRGB) ?? .white
            d.set([c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent].map(Double.init), forKey: "colour")
        }
    }

    private init() {
        d.register(defaults: Self.defaults)
        textScale = d.double(forKey: "textScale")
        unsungOpacity = d.double(forKey: "unsungOpacity")
        threeLinesLead = d.double(forKey: "threeLinesLead")
        windowWidth = d.double(forKey: "windowWidth")
        karaokePace = d.double(forKey: "karaokePace")
        albumColours = d.bool(forKey: "albumColours")
        fontFamily = d.string(forKey: "fontFamily") ?? "system-rounded"
        fontWeight = d.integer(forKey: "fontWeight")
        mode = DisplayMode(rawValue: d.string(forKey: "displayMode") ?? "") ?? .threeLines
        shadowStrength = d.double(forKey: "shadowStrength")
        hideWhenPaused = d.bool(forKey: "hideWhenPaused")
        hideWhenNoLyrics = d.bool(forKey: "hideWhenNoLyrics")
        hideInFullScreen = d.bool(forKey: "hideInFullScreen")
        songCard = d.bool(forKey: "songCard")
        hotkey = HotkeyChoice(rawValue: d.string(forKey: "hotkey") ?? "") ?? .optCmdL
        let c = d.array(forKey: "colour") as? [Double] ?? [1, 1, 1, 1]
        colour = c.count == 4 ? Color(.sRGB, red: c[0], green: c[1], blue: c[2], opacity: c[3]) : .white
    }

    func resetLook() {
        textScale = 1; unsungOpacity = 0.6; threeLinesLead = 0.6; windowWidth = 900; colour = .white; karaokePace = 1
        fontFamily = "system-rounded"; fontWeight = 3; shadowStrength = 1
    }
}

// MARK: - Global shortcut (Carbon hot keys need no Accessibility permission)

final class GlobalHotKey {
    static var action: (() -> Void)?
    private static var handlerInstalled = false
    private var ref: EventHotKeyRef?

    func set(_ choice: HotkeyChoice) {
        if let ref { UnregisterEventHotKey(ref); self.ref = nil }
        guard let combo = choice.combo else { return }
        if !Self.handlerInstalled {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                DispatchQueue.main.async { GlobalHotKey.action?() }
                return noErr
            }, 1, &spec, nil, nil)
            Self.handlerInstalled = true
        }
        let id = EventHotKeyID(signature: OSType(0x464C_5952), id: 1) // "FLYR"
        RegisterEventHotKey(combo.key, combo.modifiers, id, GetApplicationEventTarget(), 0, &ref)
    }
}

// MARK: - Start at login

enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }
    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    /// Returns an error message, or nil on success.
    static func set(_ on: Bool) -> String? {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

// MARK: - Settings window

/// Start-at-login toggle state (a class, because @State needs full Xcode to compile).
final class LoginModel: ObservableObject {
    @Published var message = ""
    @Published var on = LoginItem.isOn || LoginItem.needsApproval {
        didSet {
            guard on != (LoginItem.isOn || LoginItem.needsApproval) else { return }
            message = LoginItem.set(on) ?? ""
            if LoginItem.needsApproval {
                message = "Approve it in System Settings › General › Login Items."
            }
            let actual = LoginItem.isOn || LoginItem.needsApproval
            if on != actual { on = actual }
        }
    }
}

/// Which Settings tab is open (a class, because @State needs full Xcode to compile).
final class SettingsTabs: ObservableObject {
    @Published var tab = "appearance"
}

struct SettingsView: View {
    @ObservedObject var settings = Settings.shared
    @ObservedObject var login = LoginModel()
    @ObservedObject var tabs = SettingsTabs()

    var body: some View {
        VStack(spacing: 0) {
            LyricsPreview(settings: settings,
                          karaoke: settings.mode == .karaoke || tabs.tab == "karaoke")
            TabView(selection: $tabs.tab) {
                appearance.tabItem { Text("Appearance") }.tag("appearance")
                karaoke.tabItem { Text("Karaoke") }.tag("karaoke")
                timing.tabItem { Text("Timing") }.tag("timing")
                general.tabItem { Text("General") }.tag("general")
            }
            .padding(.top, 10)
        }
        .frame(width: 520, height: 620)
        .animation(nil, value: settings.albumColours)
    }

    private var appearance: some View {
        Form {
            Section {
                Picker("Style", selection: $settings.mode) {
                    ForEach(DisplayMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section("Font") {
                Picker("Font", selection: $settings.fontFamily) {
                    ForEach(LyricsFont.systemChoices, id: \.id) { Text($0.name).tag($0.id) }
                    Divider()
                    ForEach(Self.families, id: \.self) { Text($0).tag($0) }
                }
                Picker("Weight", selection: $settings.fontWeight) {
                    ForEach(LyricsFont.weights.indices, id: \.self) { Text(LyricsFont.weights[$0].name).tag($0) }
                }
                LabeledSlider(title: "Text size", value: $settings.textScale, range: 0.7...1.6,
                              label: "\(Int((settings.textScale * 100).rounded()))%")
            }
            Section("Colour") {
                Toggle("Colour from album cover", isOn: $settings.albumColours)
                ColorPicker(settings.albumColours ? "Fallback colour" : "Lyrics colour",
                            selection: $settings.colour, supportsOpacity: false)
                LabeledSlider(title: "Shadow strength", value: $settings.shadowStrength, range: 0...1.5, step: 0.05,
                              label: settings.shadowStrength == 0 ? "None" : "\(Int((settings.shadowStrength * 100).rounded()))%")
            }
            Section("Window") {
                LabeledSlider(title: "Width", value: $settings.windowWidth, range: 500...1600, step: 10,
                              label: "\(Int(settings.windowWidth)) pt")
            }
        }
        .formStyle(.grouped)
    }

    private var karaoke: some View {
        Form {
            Section {
                LabeledSlider(title: "Highlight pace", value: $settings.karaokePace,
                              range: 0.6...1.8, step: 0.05, label: paceLabel)
                LabeledSlider(title: "Upcoming words", value: $settings.unsungOpacity, range: 0.3...0.9,
                              label: "\(Int((settings.unsungOpacity * 100).rounded()))%")
            } footer: {
                Text("Most lyrics only mark when each line starts, so the fill speed is estimated. Raise the pace if the highlight trails the singer.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var timing: some View {
        Form {
            Section {
                LabeledSlider(title: "Three Lines shows lines early by", value: $settings.threeLinesLead,
                              range: 0...1.5, step: 0.05, label: String(format: "%.2fs", settings.threeLinesLead))
            } footer: {
                Text("For a single song that's off, use Timing in the menu bar. It's saved per song.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var general: some View {
        Form {
            Section {
                Toggle("Start at login", isOn: $login.on)
                if !login.message.isEmpty {
                    Text(login.message).font(.caption).foregroundStyle(.secondary)
                }
                Picker("Show/hide shortcut", selection: $settings.hotkey) {
                    ForEach(HotkeyChoice.allCases) { Text($0.rawValue).tag($0) }
                }
            }
            Section {
                Toggle("Show a card with the current song", isOn: $settings.songCard)
            } footer: {
                Text("A new song pops in at the top centre, then the card settles in the bottom left corner. Not shown over full-screen apps.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Hide the lyrics automatically") {
                Toggle("When music is paused", isOn: $settings.hideWhenPaused)
                Toggle("When a song has no lyrics", isOn: $settings.hideWhenNoLyrics)
                Toggle("When an app is full screen", isOn: $settings.hideInFullScreen)
            }
            Section {
                HStack {
                    Spacer()
                    Button("Reset Appearance, Karaoke & Timing") { settings.resetLook() }
                }
            }
        }
        .formStyle(.grouped)
    }
}

extension SettingsView {
    static let families = LyricsFont.installedFamilies

    var paceLabel: String {
        let p = settings.karaokePace
        let word = p < 0.9 ? "Slower" : p > 1.1 ? "Faster" : "Normal"
        return "\(word) ×\(String(format: "%.2f", p))"
    }
}

/// A live sample of the lyrics in the chosen style, font, size, colour and shadow.
/// Karaoke replays its sweep every few seconds so pace and brightness can be judged.
private struct LyricsPreview: View {
    @ObservedObject var settings: Settings
    let karaoke: Bool
    private var k: CGFloat { min(settings.textScale, 1.2) } // keep the preview a sensible height
    private static let sample = "Lyrics float right here"
    private static let loop = 4.0

    var body: some View {
        VStack(spacing: 6) {
            if karaoke {
                KaraokeText(text: Self.sample,
                            karaoke: KaraokeLine(line: LyricLine(time: 0.4, text: Self.sample), next: Self.loop),
                            clock: { $0.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.loop) },
                            font: settings.font(size: 34 * k), colour: settings.colour,
                            unsung: settings.unsungOpacity)
            } else {
                Text("the line before")
                    .font(Font(settings.font(size: 17 * k, lighter: true))).opacity(0.55)
                Text(Self.sample)
                    .font(Font(settings.font(size: 30 * k)))
                Text("and the next line waits below")
                    .font(Font(settings.font(size: 17 * k, lighter: true))).opacity(0.55)
            }
        }
        .foregroundStyle(settings.colour)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .lyricsShadow(settings.shadowStrength)
        .frame(maxWidth: .infinity, minHeight: 140)
        .padding(.horizontal, 16)
        .background(
            LinearGradient(colors: [Color(white: 0.55), Color(white: 0.12)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
    }
}

private struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double? = nil
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(label).monospacedDigit().foregroundStyle(.secondary)
            }
            if let step {
                Slider(value: $value, in: range, step: step)
            } else {
                Slider(value: $value, in: range)
            }
        }
    }
}
