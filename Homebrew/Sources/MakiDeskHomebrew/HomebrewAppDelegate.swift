import AppKit
import MakiShared
import SwiftUI

@MainActor
final class HomebrewAppDelegate: NSObject, NSApplicationDelegate {
    private let store = HomebrewStore()
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1080, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "MakiDesk Homebrew"
        window.titlebarAppearsTransparent = false
        window.contentView = NSHostingView(rootView: HomebrewRootView(store: store))
        // Center first; a saved frame from an earlier run then replaces it.
        window.center()
        window.setFrameAutosaveName("MakiDeskHomebrew")
        window.makeKeyAndOrderFront(nil)
        self.window = window
        installMainMenu()
        store.start()
    }

    /// Homebrew keeps no state in the background, so closing its window quits it.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private func installMainMenu() {
        let mainMenu = NSMenu()
        mainMenu.addItem(HelperMainMenu.appItem(appName: "MakiDesk Homebrew"))
        mainMenu.addItem(HelperMainMenu.fileItem())
        mainMenu.addItem(HelperMainMenu.editItem())
        mainMenu.addItem(HelperMainMenu.windowItem())
        NSApp.mainMenu = mainMenu
    }

    func applicationShouldHandleReopen(_ sender: NSApplication,
                                       hasVisibleWindows flag: Bool) -> Bool {
        if flag == false { window?.makeKeyAndOrderFront(nil) }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.stop()
    }
}
