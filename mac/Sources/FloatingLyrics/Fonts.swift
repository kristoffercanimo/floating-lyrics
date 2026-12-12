import AppKit
import SwiftUI

/// The four built-in system designs, then any installed font family by name.
enum LyricsFont {
    static let systemChoices: [(id: String, name: String)] = [
        ("system-rounded", "SF Rounded"),
        ("system-default", "SF Pro"),
        ("system-serif", "New York (serif)"),
        ("system-mono", "SF Mono")
    ]

    static var installedFamilies: [String] {
        NSFontManager.shared.availableFontFamilies
            .filter { !$0.hasPrefix(".") }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    static func displayName(_ id: String) -> String {
        systemChoices.first { $0.id == id }?.name ?? id
    }

    static let weights: [(name: String, value: NSFont.Weight)] = [
        ("Regular", .regular), ("Medium", .medium), ("Semibold", .semibold), ("Bold", .bold), ("Heavy", .heavy)
    ]

    /// The weight `steps` lighter than the chosen one, for the dimmer previous/next lines.
    static func lighter(_ index: Int, by steps: Int = 2) -> NSFont.Weight {
        weights[max(0, min(weights.count - 1, index) - steps)].value
    }

    /// Resolves a choice to a real font; unknown families fall back to SF Rounded.
    static func nsFont(_ id: String, size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let system = NSFont.systemFont(ofSize: size, weight: weight)
        let design: NSFontDescriptor.SystemDesign?
        switch id {
        case "system-rounded": design = .rounded
        case "system-default": return system
        case "system-serif": design = .serif
        case "system-mono": return NSFont.monospacedSystemFont(ofSize: size, weight: weight)
        default:
            let d = NSFontDescriptor(fontAttributes: [
                .family: id,
                .traits: [NSFontDescriptor.TraitKey.weight: weight.rawValue]
            ])
            if let f = NSFont(descriptor: d, size: size), f.familyName == id { return f }
            design = .rounded
        }
        return design.flatMap { system.fontDescriptor.withDesign($0) }
            .flatMap { NSFont(descriptor: $0, size: size) } ?? system
    }
}

extension Settings {
    var weightIndex: Int { min(LyricsFont.weights.count - 1, max(0, fontWeight)) }

    func font(size: CGFloat, lighter: Bool = false) -> NSFont {
        let w = lighter ? LyricsFont.lighter(weightIndex) : LyricsFont.weights[weightIndex].value
        return LyricsFont.nsFont(fontFamily, size: size, weight: w)
    }
}
