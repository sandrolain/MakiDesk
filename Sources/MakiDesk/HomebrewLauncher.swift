import AppKit

@MainActor
final class HomebrewLauncher {
    static let shared = HomebrewLauncher()
    private let appName = "MakiDeskHomebrew.app"
    private init() {}

    func open() {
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

    private func helperURL() -> URL? {
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Applications/\(appName)")
        if FileManager.default.fileExists(atPath: bundled.path) { return bundled }

        let dev = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("dist/\(appName)")
        if FileManager.default.fileExists(atPath: dev.path) { return dev }
        return nil
    }
}
