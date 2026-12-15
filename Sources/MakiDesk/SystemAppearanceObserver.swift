import AppKit

/// Keeps the helper apps in step with macOS light and dark switching when the
/// theme is "System". The palette stores its colours as hex values captured
/// when they are written, so each helper needs a fresh theme document after
/// the appearance changes.
@MainActor
final class SystemAppearanceObserver {
    static let shared = SystemAppearanceObserver()

    private static let notificationName = Notification.Name("AppleInterfaceThemeChangedNotification")
    private var observer: NSObjectProtocol?

    private init() {}

    func start() {
        guard observer == nil else { return }
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Self.notificationName,
            object: nil,
            queue: .main
        ) { _ in
            // Hop to the main actor in a task, so the appearance has updated
            // before the palette is read.
            Task { @MainActor in
                SystemAppearanceObserver.shared.appearanceChanged()
            }
        }
    }

    private func appearanceChanged() {
        guard WorkspaceStore.shared.themeID == "system" else { return }
        TerminalController.shared.themeDidChange()
        DockerController.shared.themeDidChange()
        BrowserLauncher.shared.themeDidChange()
        HomebrewLauncher.shared.themeDidChange()
        NotesHelperLauncher.shared.themeDidChange()
    }
}
