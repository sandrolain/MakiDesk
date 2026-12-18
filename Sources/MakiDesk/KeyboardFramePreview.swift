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
/// What the preview says about the frame it shows.
struct FramePreviewInfo: Equatable {
    /// The size the window will take, in points.
    let size: CGSize
    /// The size as a share of the screen's visible area, 0...1 per axis.
    let share: CGSize
    /// True when the app's minimum size is what keeps the frame this size.
    let limitedByApp: Bool

    /// A compact description of the visible-screen share occupied by a frame.
    /// Fractions are recognized within two percentage points.
    static func proportionLabel(share: CGSize) -> String {
        let tolerance: CGFloat = 0.02
        let width = share.width
        let height = share.height

        if abs(width - 1) <= tolerance && abs(height - 1) <= tolerance { return "Full" }
        if abs(width - 0.618) <= tolerance && abs(height - 0.618) <= tolerance {
            return "Golden φ"
        }
        if abs(width - 0.5) <= tolerance && abs(height - 0.5) <= tolerance { return "1/4" }

        func axisLabel(_ value: CGFloat) -> String {
            if abs(value - 1) <= tolerance { return "Full" }
            let fractions: [(CGFloat, String)] = [
                (1.0 / 2.0, "1/2"), (1.0 / 3.0, "1/3"), (2.0 / 3.0, "2/3"),
                (1.0 / 4.0, "1/4"), (3.0 / 4.0, "3/4"), (1.0 / 5.0, "1/5"),
                (2.0 / 5.0, "2/5"), (3.0 / 5.0, "3/5"), (4.0 / 5.0, "4/5")
            ]
            if let fraction = fractions.first(where: { abs(value - $0.0) <= tolerance }) {
                return fraction.1
            }
            return "\(Int((value * 100).rounded()))%"
        }

        let widthLabel = axisLabel(width)
        let heightLabel = axisLabel(height)
        if widthLabel == "Full" { return heightLabel }
        if heightLabel == "Full" { return widthLabel }
        return "\(widthLabel) × \(heightLabel)"
    }
}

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
        var info: FramePreviewInfo?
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
    func update(target: WindowController.WindowInfo, pending: Pending,
                info: FramePreviewInfo? = nil) {
        if session != nil {
            session?.target = target
            session?.pending = pending
            session?.info = info
        } else {
            session = Session(target: target, modifiers: Self.chordModifiers(),
                              pending: pending, info: info)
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
        (panel.contentView as? NSHostingView<FramePreviewBox>)?.rootView =
            FramePreviewBox(info: session.info)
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

struct FramePreviewBox: View {
    var info: FramePreviewInfo? = nil

    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(WorkspaceStore.shared.theme.accent.opacity(0.18))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(WorkspaceStore.shared.theme.accent, lineWidth: 3))
            .padding(1)
            .overlay { detail }
    }

    /// Frame proportion, size and screen share, plus an optional minimum-size note.
    @ViewBuilder private var detail: some View {
        if let info {
            VStack(spacing: 5) {
                Text(FramePreviewInfo.proportionLabel(share: info.share))
                    .font(.system(size: 50, weight: .bold, design: .rounded).monospaced())
                    .lineLimit(1)
                    .minimumScaleFactor(0.35)
                Text("\(Int(info.size.width.rounded())) × \(Int(info.size.height.rounded())) pt")
                    .font(.system(size: 21, weight: .semibold, design: .rounded).monospaced())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text("\(Int((info.share.width * 100).rounded()))% × \(Int((info.share.height * 100).rounded()))% of screen")
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if info.limitedByApp {
                    Text("App minimum size reached")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(WorkspaceStore.shared.theme.accent)
                }
            }
            .foregroundStyle(WorkspaceStore.shared.theme.text)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(WorkspaceStore.shared.theme.surface.opacity(0.92)))
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
