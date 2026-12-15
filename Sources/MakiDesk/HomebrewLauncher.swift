import AppKit
import MakiShared

@MainActor
final class HomebrewLauncher {
    static let shared = HomebrewLauncher()
    private let appName = "MakiDeskHomebrew.app"
    private let themeQueue = DispatchQueue(label: "com.makidesk.homebrew.theme", qos: .utility)
    private var themeRevision: UInt64 = 0
    private init() {}

    func open() {
        syncTheme()
        guard let url = helperURL() else {
            Confirmation.statement(
                title: "MakiDesk Homebrew is not installed",
                message: "Bundle the Homebrew helper with “task homebrew:bundle”."
            ).tell(asSheetFor: NSApp.keyWindow)
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = false
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            guard let error else { return }
            DispatchQueue.main.async {
                Confirmation.statement(
                    title: "Could not open MakiDesk Homebrew",
                    message: error.localizedDescription
                ).tell(asSheetFor: NSApp.keyWindow)
            }
        }
    }

    func themeDidChange() {
        syncTheme()
    }

    /// Writes the current palette where the helper reads it, off the main thread,
    /// and notifies the helper only when the latest write has succeeded.
    private func syncTheme() {
        themeRevision &+= 1
        let revision = themeRevision
        let document = TerminalThemeDocument(palette: WorkspaceStore.shared.theme)
        let fileURL = StoredJSONFile.defaultURL(named: HomebrewThemeSync.fileName)
        themeQueue.async { [weak self] in
            let saved = TerminalThemeStore(fileURL: fileURL).save(document)
            DispatchQueue.main.async { [weak self] in
                guard let self, saved else {
                    if !saved {
                        MakiLog.app.error("homebrew theme: save failed")
                    }
                    return
                }
                if revision == self.themeRevision {
                    DistributedNotificationCenter.default().post(
                        name: HomebrewThemeSync.didChangeNotification,
                        object: nil
                    )
                }
            }
        }
    }

    private func helperURL() -> URL? {
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Applications/\(appName)")
        if FileManager.default.fileExists(atPath: bundled.path) { return bundled }

        let dev = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("dist/\(appName)")
        if FileManager.default.fileExists(atPath: dev.path) { return dev }
        return nil
    }
}
