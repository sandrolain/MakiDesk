import Foundation

/// Shared contract between MakiDesk and the Homebrew helper for the theme file.
/// MakiDesk writes the palette to `fileName`, then posts `didChangeNotification`
/// so the running helper reloads it without a restart.
public enum HomebrewThemeSync {
    public static let fileName = "homebrew-theme.json"
    public static let didChangeNotification =
        Notification.Name("com.makidesk.homebrew.themeChanged")
}
