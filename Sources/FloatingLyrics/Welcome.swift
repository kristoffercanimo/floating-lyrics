import AppKit
import SwiftUI

/// First-launch guide: where the app lives, the one permission it needs, and the shortcut.
struct WelcomeView: View {
    @ObservedObject var settings = Settings.shared
    let openSettings: () -> Void
    let close: () -> Void

    private static let automationURL =
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 84, height: 84)
                Text("Floating Lyrics").font(.system(size: 26, weight: .bold, design: .rounded))
                Text("Synced lyrics on top of everything, from Spotify or Apple Music.")
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 16) {
                Step(symbol: "quote.bubble", title: "It lives in the menu bar",
                     detail: "Click the speech-bubble icon for style, position, timing and Settings. There's no Dock icon.")
                Step(symbol: "hand.raised", title: "Allow access when macOS asks",
                     detail: "Floating Lyrics asks to control Spotify or Music. That's only to read the song and where you are in it; it never changes your playback.") {
                    Button("Open Automation Settings") { NSWorkspace.shared.open(Self.automationURL) }
                        .controlSize(.small)
                }
                Step(symbol: "keyboard", title: settings.hotkey == .off ? "Show or hide from the menu" : "Show or hide anywhere with \(settings.hotkey.rawValue)",
                     detail: "Change the shortcut, or turn it off, in Settings › General.")
                Step(symbol: "network", title: "Lyrics come from LRCLIB",
                     detail: "To find lyrics, the song's title, artist, album and length are sent to lrclib.net. Nothing else leaves your Mac.")
            }
            HStack {
                Button("Open Settings…") { close(); openSettings() }
                Spacer()
                Button("Get Started") { close() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
        .frame(width: 480)
    }
}

private struct Step<Extra: View>: View {
    let symbol: String
    let title: String
    let detail: String
    @ViewBuilder var extra: () -> Extra

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                extra()
            }
        }
    }
}

extension Step where Extra == EmptyView {
    init(symbol: String, title: String, detail: String) {
        self.init(symbol: symbol, title: title, detail: detail) { EmptyView() }
    }
}

/// Opens a SwiftUI view in an ordinary window, bringing this menu-bar app to the front.
final class AppWindow {
    private var window: NSWindow?
    private let title: String
    private let makeView: (@escaping () -> Void) -> AnyView

    init(title: String, makeView: @escaping (@escaping () -> Void) -> AnyView) {
        self.title = title
        self.makeView = makeView
    }

    func show() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: makeView { [weak self] in
                self?.window?.close()
            }))
            w.title = title
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
