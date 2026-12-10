import AppKit

/// Is the frontmost app showing a window that fills a whole screen (full-screen video, games, slides)?
/// Window positions are readable without Screen Recording permission; titles and contents are not needed.
enum FullScreen {
    static var isActive: Bool {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.bundleIdentifier != "com.apple.finder", // the desktop isn't "full screen"
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        let screens = NSScreen.screens.map { $0.frame.size }
        return windows.contains { w in
            guard (w[kCGWindowOwnerPID as String] as? pid_t) == front.processIdentifier,
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let width = b["Width"], let height = b["Height"] else { return false }
            return screens.contains { abs($0.width - width) < 1 && abs($0.height - height) < 1 }
        }
    }
}
