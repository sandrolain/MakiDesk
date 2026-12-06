import AppKit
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
        window.center()
        window.makeKeyAndOrderFront(nil)
        self.window = window
        store.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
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
