import CoreGraphics
import Foundation

/// Layout tokens the helper apps share with MakiDesk. The radii repeat
/// `MakiRadius` in the main app, which cannot be imported here, so a card looks
/// the same in every app. Spacing is a short scale instead of ad-hoc numbers.
public enum MakiDesign {
    public enum Radius {
        public static let chip: CGFloat = 4
        public static let keycap: CGFloat = 5
        public static let control: CGFloat = 6
        public static let field: CGFloat = 7
        public static let row: CGFloat = 8
        public static let card: CGFloat = 12
        public static let panel: CGFloat = 14
    }

    public enum Spacing {
        public static let hairline: CGFloat = 2
        public static let tight: CGFloat = 4
        public static let compact: CGFloat = 6
        public static let regular: CGFloat = 8
        public static let comfortable: CGFloat = 12
        public static let loose: CGFloat = 16
        public static let spacious: CGFloat = 24
    }

    /// Reading size of list and card content, the same as MakiDesk.
    public static let contentFontSize: CGFloat = 13
}

extension TerminalThemeDocument {
    /// Whether the window background is dark, from its hex value. One
    /// implementation for every helper instead of one per app.
    public var isDark: Bool {
        MakiDesign.isDark(hex: background) ?? true
    }
}

extension MakiDesign {
    /// Relative luminance below one half; nil when `hex` is not `#RRGGBB`.
    public static func isDark(hex: String) -> Bool? {
        let trimmed = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 7, trimmed.hasPrefix("#"),
              let number = UInt32(trimmed.dropFirst(), radix: 16) else { return nil }
        let red = Double((number >> 16) & 0xFF) / 255
        let green = Double((number >> 8) & 0xFF) / 255
        let blue = Double(number & 0xFF) / 255
        return 0.2126 * red + 0.7152 * green + 0.0722 * blue < 0.5
    }
}
