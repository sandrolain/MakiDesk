import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Keyboard window commands, previewed before they are applied.
///
/// ⌃⌥ with an arrow, and the both-arrows chords, no longer move the window at
/// once. The command shows the frame the window would take, in the same overlay
/// the ⌥-drag snap uses, and the frame is applied once every key of the chord is
/// up. Presses made while the keys stay down continue the ladder from the
/// preview, so the window moves once, to where the preview was left.
///
/// Release is read from keyboard state rather than events: the chord's
/// modifiers from `NSEvent.modifierFlags`, and the arrow keys through
/// `ArrowChord.systemKeyIsDown`, which needs no Input Monitoring permission. A
/// preview whose window is no longer frontmost is dropped, not applied.
@MainActor
final class KeyboardFramePreview {
    /// What the session applies when the keys are released.
    enum Pending: Equatable {
        /// A frame with the gap already inset. `retry` is passed to `applyFrame`.
        case frame(CGRect, reason: String, retry: Bool)
        case minimize
    }

    struct Session {
        var target: WindowController.WindowInfo
        /// The chord's modifiers held when its first command arrived.
        let modifiers: NSEvent.ModifierFlags
        var pending: Pending
    }

    private static let arrowKeys = [kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow]

    private(set) var session: Session?
    /// Called on the main actor once every key of the chord is up. The owner
    /// then calls `end()` and applies what it returns.
    var onRelease: (() -> Void)?
    private var timer: Timer?
    private var panel: NSPanel?
    private var panelVisible = false

    /// The frame a preview shows for this window, if one is up for it.
    func previewFrame(for target: WindowController.WindowInfo, key: (WindowController.WindowInfo) -> String) -> CGRect? {
        guard let session, key(session.target) == key(target),
              case .frame(let frame, _, _) = session.pending else { return nil }
        return frame
    }

    /// Shows the preview for one command. The first command starts the watch
    /// on the chord's keys; later ones move the same preview.
    func update(target: WindowController.WindowInfo, pending: Pending) {
        if session != nil {
            session?.target = target
            session?.pending = pending
        } else {
            session = Session(target: target, modifiers: Self.chordModifiers(), pending: pending)
        }
        render()
        startWatching()
    }

    /// Ends the session and returns it, so the caller can apply its pending action.
    func end() -> Session? {
        let ended = session
        session = nil
        stopWatching()
        hide()
        return ended
    }

    private static func chordModifiers() -> NSEvent.ModifierFlags {
        NSEvent.modifierFlags.intersection([.control, .option, .shift, .command])
    }

    private func startWatching() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            // Added to RunLoop.main below: the poll reads UI state on main.
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopWatching() {
        timer?.invalidate()
        timer = nil
    }

    private func poll() {
        guard let session else {
            stopWatching()
            return
        }
        let modifiersDown = !NSEvent.modifierFlags.intersection(session.modifiers).isEmpty
        let arrowDown = Self.arrowKeys.contains { ArrowChord.systemKeyIsDown($0) }
        if !modifiersDown && !arrowDown {
            onRelease?()
            return
        }
        // Never apply a preview to a window the user has left behind.
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if let frontmost, frontmost != session.target.pid {
            _ = end()
        }
    }

    private func render() {
        guard let session else { return }
        guard case .frame(let frame, _, _) = session.pending else {
            hide()
            return
        }
        let panel = panel ?? makeFramePreviewPanel()
        self.panel = panel
        panel.setFrame(WindowController.flip(frame), display: true)
        if !panelVisible {
            panel.orderFrontRegardless()
            panelVisible = true
        }
    }

    private func hide() {
        guard panelVisible else { return }
        panel?.orderOut(nil)
        panelVisible = false
    }
}

/// The translucent, in-theme box both the ⌥-drag snap and the keyboard preview
/// draw: the frame that will be applied on release.
@MainActor
func makeFramePreviewPanel() -> NSPanel {
    let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
    panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.ignoresMouseEvents = true
    panel.hidesOnDeactivate = false
    panel.contentView = NSHostingView(rootView: FramePreviewBox())
    return panel
}

private struct FramePreviewBox: View {
    /// The active theme's accent, so the preview is in-theme.
    private var accent: Color { WorkspaceStore.shared.theme.accent }

    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(accent.opacity(0.18))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(accent, lineWidth: 3))
            .padding(1)
    }
}
