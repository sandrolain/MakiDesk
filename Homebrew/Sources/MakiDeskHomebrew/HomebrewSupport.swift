import AppKit
import Foundation
import MakiShared
import SwiftUI

struct HomebrewUITheme: Equatable {
    let document: TerminalThemeDocument

    init(document: TerminalThemeDocument = .fallback) {
        self.document = document.normalized()
    }

    var background: Color { Color(hex: document.background) ?? .primary.opacity(0.05) }
    var surface: Color { Color(hex: document.surface ?? document.background) ?? background }
    var selected: Color { Color(hex: document.surfaceSelected ?? document.selectionBackground) ?? accent.opacity(0.15) }
    var text: Color { Color(hex: document.foreground) ?? .primary }
    var subtext: Color { Color(hex: document.subtext ?? document.foreground) ?? .secondary }
    var accent: Color { Color(hex: document.accent ?? document.cursor) ?? .accentColor }
    var border: Color { Color(hex: document.border ?? document.selectionBackground) ?? surface }

    /// Drives the window's color scheme, so system-colored controls match the palette.
    var isDark: Bool {
        guard let rgb = NSColor(hex: document.background)?.usingColorSpace(.sRGB) else {
            return true
        }
        let luminance = 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent
            + 0.0722 * rgb.blueComponent
        return luminance < 0.5
    }
}

enum HomebrewThemeStore {
    static var fileURL: URL {
        StoredJSONFile.defaultURL(named: HomebrewThemeSync.fileName)
    }

    static func load() -> TerminalThemeDocument {
        TerminalThemeStore(fileURL: fileURL).load()
    }
}

extension Color {
    init?(hex: String) {
        guard let colour = NSColor(hex: hex) else { return nil }
        self.init(nsColor: colour)
    }
}

extension NSColor {
    convenience init?(hex value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 7, trimmed.hasPrefix("#"),
              let number = UInt32(trimmed.dropFirst(), radix: 16) else {
            return nil
        }
        self.init(srgbRed: CGFloat((number >> 16) & 0xFF) / 255,
                  green: CGFloat((number >> 8) & 0xFF) / 255,
                  blue: CGFloat(number & 0xFF) / 255,
                  alpha: 1)
    }
}
