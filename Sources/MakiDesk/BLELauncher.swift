import AppKit

/// Opens the independently bundled BLE scanner.
@MainActor
enum BLELauncher {
    static func open() {
        guard let appURL = helperURL() else {
            Confirmation.statement(
                title: "MakiDesk BLE is not installed",
                message: "Bundle the BLE scanner with “task ble:bundle”."
            ).tell(asSheetFor: NSApp.keyWindow)
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = false
        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { _, error in
            guard let error else { return }
            DispatchQueue.main.async {
                Confirmation.statement(
                    title: "Could not open MakiDesk BLE",
                    message: error.localizedDescription
                ).tell(asSheetFor: NSApp.keyWindow)
            }
        }
    }

    private static func helperURL() -> URL? {
        let bundled = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Applications/MakiDeskBLE.app")
        if FileManager.default.fileExists(atPath: bundled.path) { return bundled }

        let development = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("dist/MakiDeskBLE.app")
        return FileManager.default.fileExists(atPath: development.path) ? development : nil
    }
}
