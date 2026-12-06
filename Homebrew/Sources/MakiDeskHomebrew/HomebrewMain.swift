import AppKit

@main
enum HomebrewMain {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        let delegate = HomebrewAppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.regular)
        application.run()
    }
}
