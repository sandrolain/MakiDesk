import Foundation
import AppKit
import ApplicationServices
import SwiftUI
import Observation
import os


/// A window the switcher / search can act on.
struct ActionableWindow: Identifiable {
    let id: String
    let title: String
    let appName: String
    let frame: CGRect
    let pid: pid_t
    var minimized: Bool
    let element: AXUIElement
    let color: NSColor
    let windowID: CGWindowID?
    /// The owning application's icon (cached per pid); shown on the card.
    let icon: NSImage?
    /// Whether the window is on screen or minimised.
    var state: WindowState
    /// From the last inventory read, not a live Accessibility query.
    var fullScreen = false
}

/// Where a window currently sits, for the palette's state indicator (T5).
enum WindowState: Equatable {
    case normal
    case minimized
    case unavailable
}

/// What a group notice is for (T55): a change worth reporting, or the outcome of
/// something the user asked for. The content setting silences the first kind
/// only, so asking for an empty group never answers with silence.
enum GroupNoticeScope: Equatable, Sendable {
    case change
    case outcome
}

struct GroupNoticePolicy: Equatable, Sendable {
    var announcesChanges: Bool

    func shows(_ scope: GroupNoticeScope) -> Bool {
        announcesChanges || scope == .outcome
    }
}

@Observable
@MainActor
final class WorkspaceStore {
    var windows: [WorkspaceWindow] = []
    var selectedID: UUID?
    var status = "Starting…"
    var accessibilityTrusted = AXIsProcessTrusted()
    private var recentFocusedWindowIDs: [String] = []
    var mostRecentFocusedWindowID: String? { recentFocusedWindowIDs.first }
    @ObservationIgnored private var focusedWindowSnapshot: WindowController.Frontmost?
    @ObservationIgnored private var focusedWindowSnapshotAt = Date.distantPast
    @ObservationIgnored private var focusedWindowSnapshotPID: pid_t?

    func recentFocusSnapshot() -> WindowController.Frontmost? {
        guard Date().timeIntervalSince(focusedWindowSnapshotAt) < 0.1,
              focusedWindowSnapshotPID == NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        return focusedWindowSnapshot
    }

    @ObservationIgnored private lazy var focusReader = FocusReadCoordinator(
        frontmostTarget: {
            guard let app = NSWorkspace.shared.frontmostApplication,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
            return FocusReadCoordinator.Target(pid: app.processIdentifier, appName: app.localizedName)
        },
        indexedWindows: { WindowIndex.shared.snapshot(includeMinimized: true) },
        deliver: { [weak self] focused, pid, purposes in
            self?.applyFocusRead(focused, pid: pid, purposes: purposes)
        }
    )

    private func requestFocusRead(_ purpose: FocusReadCoordinator.Purpose) {
        focusReader.request(purpose)
    }

    private func applyFocusRead(_ focused: WindowController.Frontmost, pid: pid_t?,
                                purposes: Set<FocusReadCoordinator.Purpose>) {
        guard accessibilityTrusted else { return }
        focusedWindowSnapshot = focused
        if purposes.contains(.now) || purposes.contains(.change) {
            focusedWindowSnapshotAt = Date()
            focusedWindowSnapshotPID = pid
        }
        recordFrontmostWindowFocus(focused)
        if purposes.contains(.change) { checkFrontmostChange(focused) }
        if purposes.contains(.now) || purposes.contains(.change) {
            // A read that completed after the user moved to another app names
            // the previous one: neither the focus border nor the focus dim may
            // follow it there. The panels read the focus again instead.
            let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let current = FocusDim.readBelongsToFront(readPID: pid, frontPID: front)
                ? focused : nil
            WindowOutlineController.shared.refresh(frontmost: current)
            FocusDimController.shared.refresh(frontmost: current)
        }
    }
    var shortcutsRegistered = 0
    var shortcutsBlocked = 0

    /// Which hot keys another app owns, for the catalog and Settings (T53).
    var blockedShortcutIDs: Set<String> { shortcutManager?.blockedShortcutIDs ?? [] }
    var blockedShortcutTitles: [String] { shortcutManager?.blockedTitles ?? [] }

    /// The shortcuts in force: the table plus the user's overrides (T53). The
    /// window, the menu and the catalog read this one value.
    var shortcutBindings = ShortcutBindings.defaults
    /// What happened to `shortcuts.json` at launch, so the editor can say it.
    var shortcutFileState: ShortcutStore.State = .missing
    /// Rows the launch had to resolve out of a hand-edited or older file (Q01).
    var shortcutLoadReport = ShortcutLoadReport()
    var gap = Settings.double(.windowGap).clamped(to: 0...80)
    var showMiniMap = Settings.bool(.showMiniMap)
    var showPreview = Settings.bool(.showPreview)
    /// The utility bar (F1/F2): whether it opens on approach, how tall it is,
    /// and whether it shows the words beside the icons.
    var utilityBarEnabled = Settings.bool(.utilityBarEnabled)
    var utilityBarHeight = Int(UtilityBarModel.height(fromStored: Settings.int(.utilityBarHeight)))
    var utilityBarLabels = BarLabelMode(rawValue: Settings.string(.utilityBarLabels) ?? "") ?? .auto
    /// The bar's buttons (F1), file-backed: visibility, order inside each zone
    /// and an optional title and symbol per button, all editable by hand.
    var barConfiguration = BarConfiguration.defaults
    var barConfigurationState: BarConfigurationStore.State = .missing
    /// OCR quality and correction (T41). Languages stay automatic.
    var ocrFastRecognition = Settings.bool(.ocrFastRecognition)
    var ocrLanguageCorrection = Settings.bool(.ocrLanguageCorrection)
    /// Where the recognized text goes (T54); unknown or missing values keep the
    /// previous behaviour.
    var ocrOutput = Settings.value(.ocrOutputDestination,
                                   as: TextRecognitionOutput.self) ?? .pasteboardAndHistory
    var ocrRevealHistory = Settings.value(.ocrRevealHistory,
                                          as: OCRRevealHistory.self) ?? .never
    /// Clipboard history images (U3): kept or text only, and the budget in MB.
    var clipboardCollects = Settings.bool(.clipboardCollects)
    var clipboardKeepsImages = Settings.bool(.clipboardKeepsImages)
    var clipboardImageBudgetMB = min(max(Settings.int(.clipboardImageBudgetMB), 16), 64)
    var textRecognitionOptions: TextRecognitionOptions {
        TextRecognitionOptions(quality: ocrFastRecognition ? .fast : .accurate,
                               usesLanguageCorrection: ocrLanguageCorrection,
                               languages: [])
    }
    var miniMapPosition = Settings.value(.miniMapPosition, as: PalettePosition.self) ?? .topRight
    var themeID = PaletteTheme.normalized(Settings.string(.themeID) ?? "")
    var overlayScale = Settings.double(.overlayScale)
    var overlayOpacity = Settings.double(.overlayOpacity)
    /// The largest a palette card may get, in points (the user's size setting).
    var paletteMaxCardWidth = Settings.double(.paletteMaxCardWidth)
    /// Grid columns for the palette: 0 means "auto" (2–4 by window count), a
    /// positive value pins the count (T15).
    var paletteColumns = Settings.int(.paletteColumns)
    /// Whether the card size follows the number of windows in the session
    /// (T57). Off by default: the card is bounded by Max size alone.
    var paletteCardSizeFollowsCount = Settings.bool(.paletteCardSizeFollowsCount)
    var paletteOpacity = Settings.double(.paletteOpacity)
    /// Whether the palette cards are tinted with the per-app colour (T12).
    var paletteTintedCards = Settings.bool(.paletteTintedCards)
    /// Whether the palette opens full screen (T13).
    var paletteFullScreen = Settings.bool(.paletteFullScreen)
    var paletteScreenLocation = Settings.value(.paletteScreenLocation,
                                                as: PaletteScreenLocation.self) ?? .focusedWindow
    /// Whether the palette shows the groups column and the card badges (T55).
    /// Hiding it is a view choice: the groups, their shortcuts and the menu
    /// keep working.
    var showGroupsInPalette = Settings.bool(.showGroupsInPalette)
    /// Whether the column leaves out groups with no members (T55).
    var showEmptyGroupsInPalette = Settings.bool(.showEmptyGroupsInPalette)
    /// Whether group changes are announced in the HUD (T55). Outcomes still are.
    var announceGroupChanges = Settings.bool(.announceGroupChanges)
    var dragActivator = Settings.value(.dragActivator, as: DragActivator.self) ?? .fallback
    var dragEnabled = Settings.bool(.dragEnabled)
    var dragFromAnywhereEnabled = Settings.bool(.dragFromAnywhereEnabled)
    /// Whether the intelligent layout offers what it suggests — with the reason —
    /// instead of applying it straight away (T18).
    var layoutAsksFirst = Settings.bool(.layoutAsksFirst)
    /// Per-kind priors for the content-weighted layout (T30), 0.5 … 2.0.
    var layoutPriors: [WindowKind: Double] = WorkspaceStore.loadLayoutPriors()

    /// Motion for lists and panels (T33). macOS Reduce Motion always wins.
    var animationsEnabled = Settings.bool(.animationsEnabled)
    var animationDuration = min(max(Settings.double(.animationDuration), 0.08), 0.6)

    /// The coloured outline around the focused window (T36).
    var focusBorderEnabled = Settings.bool(.focusBorderEnabled)
    var focusBorderWidth = FocusBorder.clampedWidth(Settings.double(.focusBorderWidth))

    /// Dim everything outside the focused window (T62). Off by default: it
    /// changes the whole screen, so it is opt-in.
    var focusDimEnabled = Settings.bool(.focusDimEnabled)
    var focusDimOpacity = FocusDim.clampedOpacity(Settings.double(.focusDimOpacity))
    var focusDimFade = FocusDim.clampedFade(Settings.double(.focusDimFade))
    var focusDimColour = Settings.value(.focusDimColour, as: FocusDim.Colour.self) ?? .black
    var focusDimSource = Settings.value(.focusDimSource, as: FocusDim.Source.self) ?? .window
    var focusDimDisplayMode = Settings.value(.focusDimDisplayMode,
                                             as: FocusDim.DisplayMode.self) ?? .independent
    /// Whether clicking the desktop dims everything instead of lifting the veil.
    var focusDimDesktopDims = Settings.bool(.focusDimDesktopDims)
    /// Whether switching to another app ends the effect.
    var focusDimStopsOnAppChange = Settings.bool(.focusDimStopsOnAppChange)

    /// Pointer effects (E1–E3): a pulse, a ring that follows the pointer while
    /// presentation mode is on, and a click ripple. Nothing is on at launch.
    var pointerEffectStyle = Settings.value(.pointerEffectStyle, as: PointerEffectStyle.self)
        ?? PointerEffectSettings.defaultStyle
    var pointerEffectSize = min(max(CGFloat(Settings.double(.pointerEffectSize)),
                                    PointerEffectSettings.sizeRange.lowerBound),
                                PointerEffectSettings.sizeRange.upperBound)
    var pointerEffectIntensity = min(max(Settings.double(.pointerEffectIntensity),
                                         PointerEffectSettings.intensityRange.lowerBound),
                                     PointerEffectSettings.intensityRange.upperBound)
    var pointerPulseDuration = min(max(Settings.double(.pointerPulseDuration),
                                       PointerEffectSettings.pulseDurationRange.lowerBound),
                                   PointerEffectSettings.pulseDurationRange.upperBound)
    var pointerPresentationMinutes = min(max(Settings.int(.pointerPresentationMinutes),
                                             PointerEffectSettings.presentationMinutesRange.lowerBound),
                                         PointerEffectSettings.presentationMinutesRange.upperBound)
    /// The finite length the "No time limit" toggle goes back to. Not
    /// persisted: the persisted key already holds either the length or `0`.
    var pointerFinitePresentationMinutes = {
        let saved = Settings.int(.pointerPresentationMinutes)
        return saved > 0 ? saved : PointerEffectSettings.defaultPresentationMinutes
    }()
    var pointerEffectsInCaptures = Settings.bool(.pointerEffectsInCaptures)
    var pointerClickRipple = Settings.bool(.pointerClickRipple)
    var pointerParticleCount = min(max(Settings.int(.pointerParticleCount),
                                       PointerParticles.countRange.lowerBound),
                                   PointerParticles.countRange.upperBound)
    var pointerParticleSize = min(max(CGFloat(Settings.double(.pointerParticleSize)),
                                      PointerParticles.sizeRange.lowerBound),
                                  PointerParticles.sizeRange.upperBound)
    var pointerOrbitCount = min(max(Settings.int(.pointerOrbitCount),
                                    PointerOrbit.countRange.lowerBound),
                                PointerOrbit.countRange.upperBound)
    var pointerOrbitDotSize = min(max(CGFloat(Settings.double(.pointerOrbitDotSize)),
                                      PointerOrbit.sizeRange.lowerBound),
                                  PointerOrbit.sizeRange.upperBound)

    /// Notices (T52/T60): where they sit, how long they stay and how they are
    /// announced. `HUDController` reads the same keys through `HUDSettings`.
    var hudPosition = Settings.value(.hudPosition, as: HUDPosition.self) ?? .bottomCenter
    var hudScreen = Settings.value(.hudScreenLocation,
                                   as: PaletteScreenLocation.self) ?? .focusedWindow
    var hudBaseDuration = max(0.1, Settings.double(.hudBaseDuration))
    var hudHistoryEnabled = Settings.bool(.hudHistoryEnabled)
    var hudVoiceOver = Settings.bool(.hudVoiceOver)
    var hudCompact = Settings.bool(.hudCompact)
    var hudTextSize = min(22, max(11, Settings.double(.hudTextSize)))
    var hudKeepErrors = Settings.bool(.hudKeepErrors)

    /// The checklist card (T59). Shown only when the user asked for it, and
    /// its items are user data: a factory reset leaves them alone.
    var checklistVisible = Settings.bool(.checklistVisible)
    var checklistOpacity = ChecklistSettings.clampedOpacity(Settings.double(.checklistOpacity))
    var checklistWidth = ChecklistSettings.clampedWidth(Settings.double(.checklistWidth))
    var checklistPosition = Settings.value(.checklistPosition) ?? ChecklistSettings.defaultPosition
    var checklistScreen = Settings.value(.checklistScreen) ?? ChecklistSettings.defaultScreen

    /// Whether an annotated screenshot is also copied to the clipboard (T40).
    var screenshotCopyToClipboard = Settings.bool(.screenshotCopyToClipboard)
    /// Whether a capture macOS saved gets a notice with Shelf and Copy text
    /// (T48). Off by default: a banner for every screenshot is noise until the
    /// user asks for it.
    var screenshotSavedNotice = Settings.bool(.screenshotSavedNotice)
    /// Whether a screen recording also captures the system's own sound (T40).
    /// The microphone stays out: it needs a second permission and a mixdown.
    var recordingIncludesAudio = Settings.bool(.recordingIncludesAudio)

    /// The countdown card (T61): shown while a timer exists, unless turned off.
    var timerOverlayVisible = Settings.bool(.timerOverlayVisible)
    var timerOverlayOpacity = TimerSettings.clampedOpacity(Settings.double(.timerOverlayOpacity))
    var timerOverlayPosition = Settings.value(.timerOverlayPosition) ?? TimerSettings.defaultPosition
    var timerOverlayScreen = Settings.value(.timerOverlayScreen) ?? TimerSettings.defaultScreen
    /// A sound when a timer ends (T61). On by default: a timer that ends in
    /// silence is only half a timer.
    var timerSoundEnabled = Settings.bool(.timerSoundEnabled)
    var timerSoundName = TimerSettings.resolvedSound(Settings.string(.timerSoundName))

    var effectiveAnimationsEnabled: Bool {
        animationsEnabled && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// Shake-to-open settings for the shelf (T31).
    var shelfShakeEnabled = Settings.bool(.shelfShakeEnabled)
    var shelfShakeSensitivity = Settings.value(.shelfShakeSensitivity,
                                                as: ShelfShakeSensitivity.self) ?? .medium
    var shelfExcludedApps: [String] = UserDefaults.standard.stringArray(forKey: SettingsKey.shelfExcludedApps.rawValue) ?? []
    var macOSTilingEnabled = MacOSTiling.optionDragEnabled
    var setupCompleted = UserDefaults.standard.bool(forKey: SettingsKey.setupCompleted.rawValue)
    var screenRecordingTrusted = WindowCapture.isAuthorized
    /// The windows last ticked in the switcher, so the menu can run a layout on
    /// the same subset after the palette has closed (T14).
    var lastLayoutSelection: [ActionableWindow] = []
    /// The windows that must stay sharp under the focus dim (T62), in the order
    /// they were picked in the switcher. Session state, like the layout
    /// selection: the set is resolved against the live inventory at every plan,
    /// so a minimised window is skipped and a closed one cannot be anchored.
    var veilSelection: [ActionableWindow] = []
    /// The numbered window groups (1…9), restored at start and saved on every
    /// change by `GroupStore` (G2).
    var groups: [Int: WindowGroup] = [:]
    /// The group most recently recalled, so adding a window to it can be brought
    /// forward with it (T15) and so the palette can mark it.
    var activeGroupSlot: Int?
    /// What is in use on screen, for the menu (T17): a group's name, or
    /// "Focus". `nil` when nothing is being kept in use. This is the observable
    /// mirror of the scene, which the scene itself never needs to be.
    private(set) var sceneTitle: String?
    /// The layout the advisor proposed and is waiting to be accepted (T18). Its
    /// windows ride along out of sight, since the menu only needs the label.
    private(set) var pendingLayout: LayoutAdvice?
    /// What is being kept in use on screen, if anything (T15/T17): which windows
    /// those are, where the scene put them, and what it had to put away for them.
    @ObservationIgnored private var scene: Scene?
    /// One step back (T17): the scene that was on screen before the last
    /// transition, and where the windows it moved were standing. Overwritten by
    /// every transition, so there is exactly one level to undo.
    /// Order in which apps first received a colour this session. Assigning in
    /// first-seen order (instead of hashing to a random hue) lets the hues be
    /// evenly spaced, so open apps never end up with near-identical tones.
    /// Internal because the colour helpers live in `WorkspaceStore+Chrome`.
    @ObservationIgnored var appColorOrder: [String: Int] = [:]

    @ObservationIgnored private var sceneUndo: SceneUndo?
    /// The windows the pending advice was computed for, and the timer that lets
    /// the offer lapse (T18).
    @ObservationIgnored private var pendingLayoutSet = ArrangeableSet()
    @ObservationIgnored private var pendingLayoutTimer: Timer?

    var theme: PaletteTheme { PaletteTheme.named(themeID) }

    static let shared = WorkspaceStore()

    @ObservationIgnored private var elements: [UUID: AXUIElement] = [:]
    @ObservationIgnored private var shortcutManager: ShortcutManager?
    @ObservationIgnored private var trustTimer: Timer?
    @ObservationIgnored private var frameTimers: [String: Timer] = [:]
    @ObservationIgnored private var frameLastWritten: [String: CGRect] = [:]
    /// Increments for every accepted frame command. Async layouts and delayed
    /// scene restores use it to discard work superseded by a newer command.
    @ObservationIgnored private var frameCommandEpoch = 0
    @ObservationIgnored private var nativeDragApplyGeneration = 0
    @ObservationIgnored private var contentAnalysisTask: Task<Void, Never>?
    @ObservationIgnored private var peekCaptureTask: Task<Void, Never>?
    @ObservationIgnored private var lastFrontmostKey: String?
    @ObservationIgnored private var promptedForTrust = false
    @ObservationIgnored private var promptedForScreenRecording = false
    @ObservationIgnored private var peekCaptureGeneration = 0
    @ObservationIgnored private var didInitialRecall = false
    /// App icons by pid, so each card does not hit the filesystem (T3).
    @ObservationIgnored private var iconCache: [pid_t: NSImage] = [:]
    /// Reads and writes the groups file (G2). Injectable only for tests, which
    /// point it at a temporary directory instead of Application Support.
    @ObservationIgnored var groupStore = GroupStore()
    /// Reads and writes the utility bar's buttons file (F1). Injectable for the
    /// same reason as `groupStore`.
    @ObservationIgnored var barConfigurationStore = BarConfigurationStore()
    @ObservationIgnored private var barConfigurationModified: Date?
    /// The window designated for the peek (T16): the one ⌃⌥H shows while held.
    /// Session only — quitting forgets it — and never written to disk.
    @ObservationIgnored private var peekRef: WindowRef?
    /// The last image seen for the designated window, kept in memory for the
    /// rest of the session so a window closed since it was designated still has
    /// something to show ("Non più aperta").
    @ObservationIgnored private var peekLastImage: NSImage?
    /// Press / release / watchdog bookkeeping, kept pure and testable.
    @ObservationIgnored private let peekHold = PeekController()
    @ObservationIgnored private var peekWatchdog: Timer?
    @ObservationIgnored private var peekEscapeKey: UInt32?
    /// System notifications the peek listens for (sleep, screen lock), kept so
    /// the tokens are not lost.
    @ObservationIgnored private var systemObservers: [NSObjectProtocol] = []
    /// App name of the designated window, for the menu (T16).
    private(set) var peekName: String?
    /// Frames remembered since the last write to the groups file (T15). A drag
    /// or a recall touches the arrangement many times in a row, and rewriting
    /// the whole file each time would be wasteful: the write happens once the
    /// moving stops, and again if the app quits before the timer fires.
    @ObservationIgnored private var arrangementDirty = false
    @ObservationIgnored private var arrangementFlushTimer: Timer?
    @ObservationIgnored private var terminateObserver: NSObjectProtocol?
    @ObservationIgnored private var enhancedUIActivationObserver: NSObjectProtocol?

    // MARK: - Display transitions

    /// The display set the group arrangements currently belong to.
    @ObservationIgnored private var currentDisplayKey = ""
    /// True from the first screen notification until the desk has settled.
    /// While it is true, a rescue move is never written back as an arrangement.
    @ObservationIgnored private var displayTransitionActive = false
    /// Group arrangements saved under a display key, so a monitor that comes
    /// back gets the layout it had, not the pile-up left by its absence.
    @ObservationIgnored private var displaySnapshots: [String: [Int: [String: CGRect]]] = [:]
    @ObservationIgnored private var displaySnapshotOrder: [String] = []
    @ObservationIgnored private var displaySettleWork: DispatchWorkItem?
    @ObservationIgnored private var displayFingerprintAtSchedule = ""
    @ObservationIgnored private var displaySettleAttempts = 0
    @ObservationIgnored private var lastWakeAt = Date.distantPast
    @ObservationIgnored private var lastSettledFingerprint = ""
    @ObservationIgnored private var displayTransitionGeneration = 0
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?
    /// Display set that was active before sleep, used to avoid rescuing windows
    /// onto a temporary one-display layout while external displays reconnect.
    @ObservationIgnored private var wakeExpectedDisplayKey: String?

    /// What is on screen, in use, as the one record the scene commands work
    /// from: leaving it, undoing back to it, sending one more window to the tray.
    /// A group is a saved thing; a scene is only what is in use now, so nothing
    /// in here is ever written to disk.
    private struct Scene {
        /// Where the windows came from: a saved group's slot, or a set assembled
        /// on the spot (the ones in use, whatever put them there).
        enum Source: Equatable {
            case group(Int)
            case adHoc
        }

        var source: Source
        /// What the HUD calls it: the group's name, or "Focus".
        var title: String
        /// The windows in use, in the order they were put on screen.
        var members: [String]
        /// Where each member sits, as the scene left it. A window the scene never
        /// moved keeps the frame it already had.
        var frames: [String: CGRect]
        /// The apps the scene hid, to be shown again on the way out.
        var hiddenApps: [pid_t]
        /// The windows the scene minimised, to be restored on the way out.
        var minimizedWindows: [AXUIElement]
    }

    /// One step back (T17): what was on screen before a transition, and where the
    /// windows that transition was about to move were standing.
    private struct SceneUndo {
        var scene: Scene?
        var frames: [String: CGRect]
    }

    // Registers shortcuts, wires the event-driven window index and keeps
    // permission state live; no manual "connect" needed, no permanent polling.
    func start() {
        guard shortcutManager == nil else { return }
        reconcileDragFromAnywhereTilingPreference()
        loadGroups()
        loadBarConfiguration()
        ActiveDisplayTracker.shared.start()
        WindowIndex.shared.start()
        WindowOutlineController.shared.start()
        FocusDimController.shared.start()
        ChecklistController.shared.start()
        TimerController.shared.start()
        ScreenshotCaptureWatcher.shared.applySettings()
        ThemedTextCursor.shared.start()
        startEnhancedUIHandling()
        WindowIndex.shared.onChange = { [weak self] in
            self?.syncModel()
            WindowOutlineController.shared.refresh()
            FocusDimController.shared.refreshPlacement()
        }
        WindowIndex.shared.onFocusChange = { [weak self] in
            guard let self else { return }
            if let snapshot = self.recentFocusSnapshot() {
                self.checkFrontmostChange(snapshot)
                WindowOutlineController.shared.refresh(frontmost: snapshot)
                FocusDimController.shared.refresh(frontmost: snapshot)
            } else {
                self.requestFocusRead(.change)
            }
        }
        WindowIndex.shared.onGeometryNow = { WindowOutlineController.shared.refreshGeometry() }
        WindowIndex.shared.onGeometryChanged = { [weak self] element, frame in
            self?.syncWindowGeometry(element: element, frame: frame)
            WindowOutlineController.shared.refreshGeometry(for: element, frame: frame)
        }
        WindowIndex.shared.onFocusNow = { [weak self] in
            self?.requestFocusRead(.now)
        }
        WindowIndex.shared.onScreenChange = { [weak self] in self?.handleScreenChange() }
        WindowIndex.shared.onApplicationTerminated = { [weak self] pid in
            self?.iconCache[pid] = nil
            self?.recentFocusedWindowIDs.removeAll { $0.hasPrefix("\(pid)-") }
            self?.sizeLimits.forget(pid: pid)
            AXEnhancedUIController.applicationDidTerminate(pid: pid)
        }
        // Which display set the saved arrangements belong to. Read once at
        // start; a screen notification starts a transition from there.
        if currentDisplayKey.isEmpty {
            currentDisplayKey = DisplayLayoutIdentity.key(for: NSScreen.screens)
            lastSettledFingerprint = DisplayFingerprint(screens: NSScreen.screens).signature
        }
        // A wake brings the displays back one at a time; a short settle would
        // reconcile the one-screen desk in between.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleWake() }
        }
        startGlobalShortcuts()
        checkTrust()
        if !accessibilityTrusted { scheduleTrustPoll() }
        // The arrangement is written on a short debounce; a quit in the middle
        // of that window must not lose it (T15). The peek is session state: the
        // window it put away comes back on the way out, or quitting MakiDesk
        // would leave it hidden with nothing left to show it.
        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // Registered on the main queue: the callbacks below are main-actor.
            MainActor.assumeIsolated {
                self?.clearPeek(announce: false)
                self?.flushArrangement()
            }
        }
        // The peek overlay must not outlive the desktop it was shown on: a lock
        // or a sleep takes the key away, and the release that would have closed
        // it never arrives (T16).
        systemObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.hidePeek() }
        })
        systemObservers.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.hidePeek() }
        })
    }

    private func startEnhancedUIHandling() {
        guard enhancedUIActivationObserver == nil else { return }
        enhancedUIActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            let pid = application.processIdentifier
            let bundleIdentifier = application.bundleIdentifier
            Task { @MainActor [weak self] in
                self?.scheduleEnhancedUIDisable(pid: pid, bundleIdentifier: bundleIdentifier)
            }
        }
        if let application = NSWorkspace.shared.frontmostApplication {
            scheduleEnhancedUIDisable(pid: application.processIdentifier,
                                      bundleIdentifier: application.bundleIdentifier)
        }
    }

    private func scheduleEnhancedUIDisable(pid: pid_t, bundleIdentifier: String?) {
        guard AXEnhancedUIController.isChromiumBundle(bundleIdentifier),
              !NSWorkspace.shared.isVoiceOverEnabled,
              !NSWorkspace.shared.isSwitchControlEnabled else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(50)) { [weak self] in
            Task { @MainActor [weak self] in
                guard self != nil, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
                DispatchQueue.global(qos: .utility).async {
                    AXEnhancedUIController.disableForChromiumApplication(pid: pid)
                }
            }
        }
    }

    private func scheduleTrustPoll() {
        guard trustTimer == nil else { return }
        trustTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkTrust() }
        }
    }

    private func checkFrontmostChange(_ frontmost: WindowController.Frontmost) {
        guard showMiniMap, accessibilityTrusted else { return }
        switch frontmost {
        case let .window(target):
            let key = target.id
            guard key != lastFrontmostKey else { return }
            lastFrontmostKey = key
            showMiniMapIfEnabled(for: target, frame: target.frame)
        case .desktop:
            // The desktop is not a window: no box round the whole screen. The
            // map comes up without a callout, and any previous one goes away.
            guard lastFrontmostKey != nil else { return }
            lastFrontmostKey = nil
            showMiniMapIfEnabled()
        case .none:
            return
        }
    }

    func checkTrust() {
        let trusted = AXIsProcessTrusted()
        let changed = trusted != accessibilityTrusted
        accessibilityTrusted = trusted
        if changed { MakiLog.app.notice("accessibility trust changed -> \(trusted, privacy: .public)") }
        if trusted {
            // Accessibility has no change notification: once granted we can stop
            // polling. A revoked permission is caught by the next command.
            trustTimer?.invalidate()
            trustTimer = nil
            if changed || windows.isEmpty { refreshRealWindows() }
            maybePromptForScreenRecording()
        } else {
            scheduleTrustPoll()
            if !promptedForTrust {
                promptedForTrust = true
                _ = WindowController.requestAccessibilityPermission()
            }
            status = "Accessibility not granted · open Settings"
        }
        WindowOutlineController.shared.applySettings()
    }

    /// An auxiliary helper is frontmost: suspend unrelated global keys, while
    /// keeping its launch key and the shared window commands available.
    private var terminalIsFrontmost = false
    private var dockerIsFrontmost = false
    private var browserIsFrontmost = false
    private var notesIsFrontmost = false

    func setTerminalFrontmost(_ frontmost: Bool) {
        terminalIsFrontmost = frontmost
        applyAuxiliaryShortcutSuspension()
    }

    func setDockerFrontmost(_ frontmost: Bool) {
        dockerIsFrontmost = frontmost
        applyAuxiliaryShortcutSuspension()
    }

    func setBrowserFrontmost(_ frontmost: Bool) {
        browserIsFrontmost = frontmost
        applyAuxiliaryShortcutSuspension()
    }

    func setNotesFrontmost(_ frontmost: Bool) {
        notesIsFrontmost = frontmost
        applyAuxiliaryShortcutSuspension()
    }

    private func applyAuxiliaryShortcutSuspension() {
        var keeping: Set<String> = [
            "app.terminal", "app.terminalQuake", "app.docker", "app.browser", "panel.notes",
        ]
        let defaults = UserDefaults.standard
        let keepsWindowRows = (defaults.object(forKey: SettingsKey.keepTerminalWindowShortcuts.rawValue)
            as? Bool) ?? true
        if keepsWindowRows {
            keeping.formUnion(ShortcutDefinitions.windowShortcutIDs)
        }
        shortcutManager?.setSuspended(
            terminalIsFrontmost || dockerIsFrontmost || browserIsFrontmost || notesIsFrontmost,
            keeping: keeping
        )
    }

    /// Re-applies the auxiliary suspension after the preference changes.
    func refreshTerminalShortcutSuspension() {
        applyAuxiliaryShortcutSuspension()
    }

    func openAccessibilitySettings() { WindowController.openAccessibilitySettings() }
    func openScreenRecordingSettings() { WindowController.openScreenRecordingSettings() }

    /// Screen Recording has no change notification either; the UI calls this to
    /// re-read the current state after the user visits System Settings.
    func refreshPermissionState() {
        accessibilityTrusted = AXIsProcessTrusted()
        screenRecordingTrusted = WindowCapture.isAuthorized
        WindowOutlineController.shared.applySettings()
    }

    // MARK: - Screen Recording

    private func maybePromptForScreenRecording() {
        guard showPreview, !screenRecordingTrusted, !promptedForScreenRecording else { return }
        promptedForScreenRecording = true
        requestScreenRecording()
    }

    func requestScreenRecording() {
        _ = WindowCapture.requestAuthorization()
        screenRecordingTrusted = WindowCapture.isAuthorized
    }

    // MARK: - Environment (Settings diagnostics)

    var bundleVersion: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        switch (short, build) {
        case let (short?, build?): return "\(short) (\(build))"
        case let (short?, nil): return short
        default: return "development build"
        }
    }

    /// What "Copy diagnostics" reports (R11). Read on demand, never polled.
    var diagnostics: DiagnosticsReport {
        let versions = ProcessInfo.processInfo.operatingSystemVersion
        var fileState: String
        switch shortcutFileState {
        case .missing: fileState = "absent, defaults in use"
        case .loaded: fileState = "loaded"
        case .corrupt: fileState = "unreadable, set aside"
        case let .futureVersion(version): fileState = "from a newer version (\(version)), read-only"
        }
        if shortcutLoadReport.isEmpty == false {
            fileState += ", \(shortcutLoadReport.changedCount) row(s) resolved"
        }
        return DiagnosticsReport(
            appVersion: bundleVersion,
            macOS: "\(versions.majorVersion).\(versions.minorVersion).\(versions.patchVersion)",
            accessibility: accessibilityTrusted,
            screenRecording: screenRecordingTrusted,
            shortcutsRegistered: shortcutsRegistered,
            shortcutsBlocked: shortcutsBlocked,
            shortcutsModified: shortcutBindings.modifiedCount,
            shortcutFile: fileState,
            windows: WindowIndex.shared.snapshot().count,
            groups: groups.count
        )
    }

    var bundleIdentifier: String { Bundle.main.bundleIdentifier ?? "com.makidesk.app" }

    /// TCC keys permissions by the app's path: a build run from the build folder
    /// loses the grant as soon as it is moved or rebuilt.
    var isInApplications: Bool {
        let path = Bundle.main.bundlePath
        return path.hasPrefix("/Applications/") || path.hasPrefix(NSHomeDirectory() + "/Applications/")
    }

    func startGlobalShortcuts() {
        let snapshot = ShortcutStore().load()
        shortcutBindings = snapshot.bindings
        shortcutFileState = snapshot.state
        shortcutLoadReport = snapshot.report
        if case let .futureVersion(version) = snapshot.state {
            MakiLog.shortcuts.error("shortcuts: file from a newer version \(version, privacy: .public); defaults in use")
        }
        if let from = snapshot.migratedFrom {
            // A file from the older table: the new defaults are in force, the
            // user's overrides were re-resolved, and the file is rewritten once
            // so the notice is not repeated at every launch (S05).
            if case let .failure(error) = ShortcutStore().save(snapshot.bindings) {
                MakiLog.shortcuts.error("shortcuts: migration not saved (\(error.localizedDescription, privacy: .public))")
            }
            let changed = snapshot.report.changedCount
            HUDController.shared.show(HUDMessage.shortcutsMigrated(
                from: from, to: ShortcutStore.currentVersion, changed: changed))
        }
        let manager = ShortcutManager { [weak self] action in
            self?.applyShortcut(action)
        }
        manager.start(bindings: snapshot.bindings)
        // The peek's hold key (T16) needs both halves of the press, so it lives
        // apart from the fixed table above.
        if manager.registerPeekHold(
            onPress: { [weak self] in self?.showPeek() },
            onRelease: { [weak self] in self?.hidePeek() }
        ) == nil {
            MakiLog.shortcuts.error("peek hold key unavailable: ⌃⌥H is taken by another app")
        }
        shortcutManager = manager
        shortcutsRegistered = manager.registeredCount
        shortcutsBlocked = manager.failedCount
    }

    // MARK: - Remapping (T53)

    /// Records a combination for one row. Validation, the system's answer and
    /// the save all happen before anything is announced; on any failure the
    /// previous table stays in force, so a row is never left mute.
    @discardableResult
    func setShortcut(_ binding: ShortcutBinding, for id: String) -> ShortcutEditResult {
        guard let definition = ShortcutDefinitions.definition(id: id), definition.isGlobal else {
            return .rejected(.noKey)
        }
        if let error = shortcutBindings.validationError(for: binding, for: id) {
            return .rejected(error)
        }
        let previous = shortcutBindings
        var updated = previous
        updated.set(binding, for: id)
        guard updated != previous else { return .applied }
        // Asking the system first keeps a taken combination from replacing a
        // working one. The row's own combination is already ours, so skip the
        // probe in that case.
        if let manager = shortcutManager,
           binding.normalized != previous.binding(for: id),
           manager.canRegister(binding) == false {
            return .rejected(.unavailableBySystem)
        }
        guard applyShortcutBindings(updated) else { return .rejected(.notSaved) }
        if shortcutManager?.blockedShortcutIDs.contains(id) == true {
            _ = applyShortcutBindings(previous)
            return .rejected(.unavailableBySystem)
        }
        announceShortcutChange(HUDMessage.shortcutUpdated(
            title: definition.title, keys: shortcutBindings.binding(for: id)?.display))
        return .applied
    }

    /// Turns one command off: it keeps its row in the catalog and the menu,
    /// but owns no hot key until it is recorded again.
    @discardableResult
    func disableShortcut(_ id: String) -> ShortcutEditResult {
        guard let definition = ShortcutDefinitions.definition(id: id), definition.isGlobal else {
            return .rejected(.noKey)
        }
        var updated = shortcutBindings
        updated.disable(id)
        guard updated != shortcutBindings else { return .applied }
        guard applyShortcutBindings(updated) else { return .rejected(.notSaved) }
        announceShortcutChange(HUDMessage.shortcutTurnedOff(title: definition.title))
        return .applied
    }

    @discardableResult
    func restoreShortcut(_ id: String) -> ShortcutEditResult {
        guard let definition = ShortcutDefinitions.definition(id: id), definition.isGlobal else {
            return .rejected(.noKey)
        }
        var updated = shortcutBindings
        updated.restore(id)
        guard updated != shortcutBindings else { return .applied }
        guard applyShortcutBindings(updated) else { return .rejected(.notSaved) }
        announceShortcutChange(HUDMessage.shortcutRestored(
            title: definition.title, keys: shortcutBindings.binding(for: id)?.display))
        return .applied
    }

    /// Puts the whole table back to the one in `ShortcutDefinitions`.
    @discardableResult
    func restoreAllShortcuts() -> ShortcutEditResult {
        guard shortcutBindings.modifiedCount > 0 else { return .applied }
        var updated = shortcutBindings
        updated.restoreAll()
        guard applyShortcutBindings(updated) else { return .rejected(.notSaved) }
        announceShortcutChange(HUDMessage.shortcutsRestored)
        return .applied
    }

    private func applyShortcutBindings(_ updated: ShortcutBindings) -> Bool {
        if case let .failure(error) = ShortcutStore().save(updated) {
            MakiLog.shortcuts.error("shortcuts: save failed (\(error.localizedDescription, privacy: .public))")
            status = "Shortcut not saved"
            return false
        }
        shortcutBindings = updated
        shortcutFileState = .loaded
        // An edit can never leave two rows on one combination: validation runs
        // before the save, so there is nothing left to report (Q01).
        shortcutLoadReport = ShortcutLoadReport()
        shortcutManager?.reload(updated)
        shortcutsRegistered = shortcutManager?.registeredCount ?? 0
        shortcutsBlocked = shortcutManager?.failedCount ?? 0
        return true
    }

    private func announceShortcutChange(_ message: HUDMessage) {
        HUDController.shared.show(message)
        // The status line is the short log of the last action, not a notice:
        // it takes the text but is not part of the catalog (R04).
        status = message.detail.map { "\(message.title) · \($0)" } ?? message.title
    }

    func updateGap(_ value: Double) {
        gap = value.clamped(to: 0...80)
        Settings.set(gap, for: .windowGap)
        // The checklist sits on the same margin as the windows.
        ChecklistController.shared.applySettings()
    }

    // MARK: - Notices (T52/T60)

    func updateHUDPosition(_ value: HUDPosition) {
        hudPosition = value
        Settings.set(value.rawValue, for: .hudPosition)
    }

    func updateHUDScreen(_ value: PaletteScreenLocation) {
        hudScreen = value
        Settings.set(value.rawValue, for: .hudScreenLocation)
    }

    func updateHUDBaseDuration(_ value: Double) {
        // The slider offers 1…5 s; a shorter value would make the queue turn
        // over before it can be read.
        hudBaseDuration = min(max(value, 1), 5)
        Settings.set(hudBaseDuration, for: .hudBaseDuration)
    }

    func updateHUDTextSize(_ value: Double) {
        hudTextSize = min(max(value, 11), 22)
        Settings.set(hudTextSize, for: .hudTextSize)
    }

    func updateHUDHistoryEnabled(_ value: Bool) {
        hudHistoryEnabled = value
        Settings.set(value, for: .hudHistoryEnabled)
    }

    func updateHUDVoiceOver(_ value: Bool) {
        hudVoiceOver = value
        Settings.set(value, for: .hudVoiceOver)
    }

    func updateHUDCompact(_ value: Bool) {
        hudCompact = value
        Settings.set(value, for: .hudCompact)
    }

    func updateHUDKeepErrors(_ value: Bool) {
        hudKeepErrors = value
        Settings.set(value, for: .hudKeepErrors)
    }

    func updateMiniMapVisibility(_ value: Bool) {
        showMiniMap = value
        Settings.set(value, for: .showMiniMap)
    }

    /// The utility bar's preferences. The controller re-reads them after every
    /// change, so it can stop its pointer sampling the moment the bar is turned
    /// off.
    func updateUtilityBarEnabled(_ value: Bool) {
        utilityBarEnabled = value
        Settings.set(value, for: .utilityBarEnabled)
        UtilityBarController.shared.applySettings()
    }

    func updateUtilityBarHeight(_ value: Int) {
        let clamped = min(max(value, Int(UtilityBarModel.heightRange.lowerBound)),
                          Int(UtilityBarModel.heightRange.upperBound))
        utilityBarHeight = clamped
        Settings.set(clamped, for: .utilityBarHeight)
        UtilityBarController.shared.applySettings()
    }

    func updateUtilityBarLabels(_ value: BarLabelMode) {
        utilityBarLabels = value
        Settings.set(value.rawValue, for: .utilityBarLabels)
        UtilityBarController.shared.applySettings()
    }

    /// Shows or hides one button. The right-hand controls are not offered, and
    /// a file from a newer version is left untouched.
    func updateBarItemVisibility(_ id: String, shown: Bool) {
        guard BarItemCatalog.hideable.contains(where: { $0.id == id }) else { return }
        guard barConfigurationState.isWritable else { return }
        var configuration = barConfiguration
        configuration.setVisible(shown, for: id)
        updateBarConfiguration(configuration)
    }

    /// Moves one button up or down inside its zone.
    func moveBarItem(_ id: String, by step: Int) {
        guard barConfigurationState.isWritable else { return }
        var configuration = barConfiguration
        configuration.move(id, by: step)
        updateBarConfiguration(configuration)
    }

    /// Renames one button; an empty name restores the catalog's.
    func updateBarItemTitle(_ id: String, _ title: String) {
        guard BarItemCatalog.hideable.contains(where: { $0.id == id }) else { return }
        guard barConfigurationState.isWritable else { return }
        var configuration = barConfiguration
        configuration.setTitle(title, for: id)
        updateBarConfiguration(configuration)
    }

    /// Replaces the whole configuration, for the factory reset and for
    /// "Show all".
    func updateBarConfiguration(_ configuration: BarConfiguration) {
        guard barConfigurationState.isWritable else { return }
        barConfiguration = configuration
        if barConfigurationStore.save(configuration) {
            barConfigurationState = .loaded
            barConfigurationModified = barConfigurationStore.modificationDate()
        }
    }

    /// Turns every button back on, keeping the file's order and any renamed
    /// title or symbol.
    func showAllBarButtons() {
        guard barConfigurationState.isWritable else { return }
        var configuration = barConfiguration
        for id in BarItemCatalog.hideable.map(\.id) {
            configuration.setVisible(true, for: id)
        }
        updateBarConfiguration(configuration)
    }

    /// Deletes the file so the defaults apply again. A file written by a newer
    /// version stays, as with the dropzones: it is read-only, not ours.
    func resetBarConfiguration() {
        guard barConfigurationStore.remove() else { return }
        // The old hidden list would otherwise migrate back on the next launch.
        Settings.remove(.utilityBarHiddenItems)
        barConfiguration = .defaults
        barConfigurationState = .missing
        barConfigurationModified = nil
    }

    /// Writes the file if it does not exist yet, then shows it in the Finder so
    /// it can be edited by hand.
    func revealBarConfigurationFile() {
        if FileManager.default.fileExists(atPath: barConfigurationStore.fileURL.path) == false {
            updateBarConfiguration(barConfiguration)
        }
        NSWorkspace.shared.activateFileViewerSelecting([barConfigurationStore.fileURL])
    }

    /// What the bar asks before it appears: one `stat`, and a read only when the
    /// file changed. A hand edit applies without a relaunch.
    func reloadBarConfigurationIfChanged() {
        guard let date = barConfigurationStore.modificationDate() else {
            if barConfigurationModified != nil { loadBarConfiguration() }
            return
        }
        guard date != barConfigurationModified else { return }
        loadBarConfiguration()
    }

    func updateShowPreview(_ value: Bool) {
        showPreview = value
        Settings.set(value, for: .showPreview)
        if value { maybePromptForScreenRecording() }
    }

    func updateOCRFastRecognition(_ value: Bool) {
        ocrFastRecognition = value
        Settings.set(value, for: .ocrFastRecognition)
    }

    func updateOCRLanguageCorrection(_ value: Bool) {
        ocrLanguageCorrection = value
        Settings.set(value, for: .ocrLanguageCorrection)
    }

    func updateOCROutput(_ value: TextRecognitionOutput) {
        ocrOutput = value
        Settings.set(value.rawValue, for: .ocrOutputDestination)
    }

    func updateOCRRevealHistory(_ value: OCRRevealHistory) {
        ocrRevealHistory = value
        Settings.set(value.rawValue, for: .ocrRevealHistory)
    }

    func updateClipboardCollects(_ value: Bool) {
        clipboardCollects = value
        Settings.set(value, for: .clipboardCollects)
        ClipboardHistory.shared.setCollects(value)
    }

    func updateClipboardKeepsImages(_ value: Bool) {
        clipboardKeepsImages = value
        Settings.set(value, for: .clipboardKeepsImages)
        ClipboardHistory.shared.configure(keepsImages: value,
                                          budgetMB: clipboardImageBudgetMB)
    }

    func updateClipboardImageBudgetMB(_ value: Int) {
        clipboardImageBudgetMB = min(max(value, 16), 64)
        Settings.set(clipboardImageBudgetMB, for: .clipboardImageBudgetMB)
        ClipboardHistory.shared.configure(keepsImages: clipboardKeepsImages,
                                          budgetMB: clipboardImageBudgetMB)
    }

    func updateMiniMapPosition(_ value: PalettePosition) {
        miniMapPosition = value
        Settings.set(value.rawValue, for: .miniMapPosition)
    }

    func updateTheme(_ value: String) {
        themeID = value
        Settings.set(value, for: .themeID)
        NotificationCenter.default.post(name: .makiDeskThemeChanged, object: nil)
        // Helper apps follow the palette too and reload their theme document.
        TerminalController.shared.themeDidChange()
        DockerController.shared.themeDidChange()
        BrowserLauncher.shared.themeDidChange()
        HomebrewLauncher.shared.themeDidChange()
        NotesHelperLauncher.shared.themeDidChange()
    }

    func updateOverlayScale(_ value: Double) {
        overlayScale = value.clamped(to: 0.7...1.6)
        Settings.set(overlayScale, for: .overlayScale)
    }

    func updateOverlayOpacity(_ value: Double) {
        overlayOpacity = value.clamped(to: 0.4...1.0)
        Settings.set(overlayOpacity, for: .overlayOpacity)
    }

    /// Sets the largest a palette card may get (points). If the chosen number of
    /// columns would overflow the screen, cards shrink below this to fit (T15).
    func updatePaletteMaxCardWidth(_ value: Double) {
        paletteMaxCardWidth = value.clamped(to: 160...480)
        Settings.set(paletteMaxCardWidth, for: .paletteMaxCardWidth)
        WindowPalette.shared.applySettings(from: self)
    }

    /// Pins the palette grid columns; 0 restores the automatic count (T15).
    func updatePaletteColumns(_ value: Int) {
        paletteColumns = max(0, min(8, value))
        Settings.set(paletteColumns, for: .paletteColumns)
        WindowPalette.shared.applySettings(from: self)
    }

    /// Lets the card size follow the number of windows (T57).
    func updatePaletteCardSizeFollowsCount(_ value: Bool) {
        paletteCardSizeFollowsCount = value
        Settings.set(value, for: .paletteCardSizeFollowsCount)
        WindowPalette.shared.applySettings(from: self)
    }

    func updatePaletteOpacity(_ value: Double) {
        paletteOpacity = value.clamped(to: 0.5...1.0)
        Settings.set(paletteOpacity, for: .paletteOpacity)
    }

    /// Tints the palette cards with the per-app colour, or leaves them neutral.
    func updatePaletteTintedCards(_ value: Bool) {
        paletteTintedCards = value
        Settings.set(value, for: .paletteTintedCards)
        WindowPalette.shared.applySettings(from: self)
    }

    /// Opens the window switcher full screen (T13), or in the compact panel.
    func updatePaletteFullScreen(_ value: Bool) {
        paletteFullScreen = value
        Settings.set(value, for: .paletteFullScreen)
        WindowPalette.shared.applySettings(from: self)
    }

    func updatePaletteScreenLocation(_ value: PaletteScreenLocation) {
        paletteScreenLocation = value
        Settings.set(value.rawValue, for: .paletteScreenLocation)
        // Placement is chosen at the next opening, so an open session stays put.
    }

    /// Shows or hides the groups column and the card badges (T55).
    func updatePaletteGroupsVisibility(_ value: Bool) {
        showGroupsInPalette = value
        Settings.set(value, for: .showGroupsInPalette)
        WindowPalette.shared.applySettings(from: self)
    }

    /// Whether the groups column lists groups with no members (T55).
    func updatePaletteEmptyGroups(_ value: Bool) {
        showEmptyGroupsInPalette = value
        Settings.set(value, for: .showEmptyGroupsInPalette)
        WindowPalette.shared.applySettings(from: self)
    }

    /// Turns the informative group notices on or off; outcomes are not affected
    /// (T55).
    func updateGroupAnnouncements(_ value: Bool) {
        announceGroupChanges = value
        Settings.set(value, for: .announceGroupChanges)
    }

    func updateDragActivator(_ value: DragActivator) {
        dragActivator = value
        Settings.set(value.rawValue, for: .dragActivator)
    }

    func updateDragEnabled(_ value: Bool) {
        dragEnabled = value
        Settings.set(value, for: .dragEnabled)
        WindowDrag.shared.dragEnabledDidChange(value)
    }

    func updateDragFromAnywhereEnabled(_ value: Bool) {
        if value, !dragFromAnywhereEnabled, MacOSTiling.optionDragEnabled {
            Settings.set(true, for: .dragFromAnywhereRestoresMacOSTiling)
            setMacOSTilingPreference(false)
        } else if !value, Settings.bool(.dragFromAnywhereRestoresMacOSTiling) {
            Settings.set(false, for: .dragFromAnywhereRestoresMacOSTiling)
            setMacOSTilingPreference(true)
        }
        dragFromAnywhereEnabled = value
        Settings.set(value, for: .dragFromAnywhereEnabled)
        WindowDrag.shared.setDragFromAnywhereEnabled(value)
    }

    private func reconcileDragFromAnywhereTilingPreference() {
        guard Settings.bool(.dragFromAnywhereRestoresMacOSTiling) else { return }
        if dragFromAnywhereEnabled {
            if MacOSTiling.optionDragEnabled {
                setMacOSTilingPreference(false)
            }
        } else {
            Settings.set(false, for: .dragFromAnywhereRestoresMacOSTiling)
            setMacOSTilingPreference(true)
        }
    }

    func updateLayoutAsksFirst(_ value: Bool) {
        layoutAsksFirst = value
        Settings.set(value, for: .layoutAsksFirst)
    }

    private static func loadLayoutPriors() -> [WindowKind: Double] {
        var priors = LayoutAdvisor.defaultPriors
        if let stored = UserDefaults.standard.dictionary(forKey: SettingsKey.layoutPriors.rawValue) {
            for (key, value) in stored {
                if let kind = WindowKind(rawValue: key), let number = value as? NSNumber {
                    priors[kind] = min(max(number.doubleValue, 0.5), 2.0)
                }
            }
        }
        return priors
    }

    func layoutPrior(_ kind: WindowKind) -> Double {
        layoutPriors[kind] ?? LayoutAdvisor.defaultPriors[kind] ?? 1.0
    }

    func updateAnimationsEnabled(_ value: Bool) {
        animationsEnabled = value
        Settings.set(value, for: .animationsEnabled)
    }

    func updateAnimationDuration(_ value: Double) {
        let clamped = min(max(value, 0.08), 0.6)
        animationDuration = clamped
        Settings.set(clamped, for: .animationDuration)
    }

    func updateFocusBorderEnabled(_ value: Bool) {
        focusBorderEnabled = value
        Settings.set(value, for: .focusBorderEnabled)
        WindowOutlineController.shared.applySettings()
    }

    func updateFocusBorderWidth(_ value: Double) {
        let clamped = FocusBorder.clampedWidth(value)
        focusBorderWidth = clamped
        Settings.set(clamped, for: .focusBorderWidth)
        WindowOutlineController.shared.applySettings()
    }

    /// Turns the focus dim on or off. `announce` is off for a factory reset,
    /// which must not post notices.
    func updateFocusDimEnabled(_ value: Bool, announce: Bool = true) {
        focusDimEnabled = value
        Settings.set(value, for: .focusDimEnabled)
        FocusDimController.shared.applySettings()
        guard announce else { return }
        if value, focusDimSource == .selection, veilSelection.isEmpty {
            // Nothing would stay sharp, so the veil cannot come up: say what
            // creates the set instead of leaving an effect that does nothing.
            HUDController.shared.show(HUDMessage.switcherSnapHint)
            return
        }
        HUDController.shared.show(HUDMessage.focusDim(active: value))
    }

    func updateFocusDimOpacity(_ value: Double) {
        let clamped = FocusDim.clampedOpacity(value)
        focusDimOpacity = clamped
        Settings.set(clamped, for: .focusDimOpacity)
        FocusDimController.shared.applySettings()
    }

    func updateFocusDimFade(_ value: Double) {
        let clamped = FocusDim.clampedFade(value)
        focusDimFade = clamped
        Settings.set(clamped, for: .focusDimFade)
        FocusDimController.shared.applySettings()
    }

    func updateFocusDimColour(_ value: FocusDim.Colour) {
        focusDimColour = value
        Settings.set(value.rawValue, for: .focusDimColour)
        FocusDimController.shared.applySettings()
    }

    /// Adds or removes `window` from the keep-sharp set (T62): the direct way to
    /// say which windows the veil must leave clear, one pick per window and no
    /// group needed. Turning the set on while the dim is already up also
    /// switches its source, so the pick has a visible effect instead of
    /// collecting windows the veil is not looking at.
    func toggleVeilSelection(_ window: ActionableWindow) {
        let ids = FocusDim.toggled(veilSelection.map(\.id), with: window.id)
        var byID = Dictionary(veilSelection.map { ($0.id, $0) },
                              uniquingKeysWith: { _, new in new })
        byID[window.id] = window
        veilSelection = ids.compactMap { byID[$0] }
        guard focusDimEnabled else { return }
        if focusDimSource == .selection {
            // Not `refreshPlacement`: with an empty set the veil was hidden, and
            // only a full re-plan brings it back.
            FocusDimController.shared.applySettings()
        } else {
            updateFocusDimSource(.selection)
        }
    }

    func updateFocusDimSource(_ value: FocusDim.Source) {
        focusDimSource = value
        Settings.set(value.rawValue, for: .focusDimSource)
        FocusDimController.shared.applySettings()
    }

    func updateFocusDimDisplayMode(_ value: FocusDim.DisplayMode) {
        focusDimDisplayMode = value
        Settings.set(value.rawValue, for: .focusDimDisplayMode)
        FocusDimController.shared.applySettings()
    }

    func updateFocusDimDesktopDims(_ value: Bool) {
        focusDimDesktopDims = value
        Settings.set(value, for: .focusDimDesktopDims)
        FocusDimController.shared.applySettings()
    }

    func updateFocusDimStopsOnAppChange(_ value: Bool) {
        focusDimStopsOnAppChange = value
        Settings.set(value, for: .focusDimStopsOnAppChange)
    }

    // MARK: - Pointer effects (E1–E3)

    func updatePointerEffectStyle(_ value: PointerEffectStyle) {
        pointerEffectStyle = value
        Settings.set(value.rawValue, for: .pointerEffectStyle)
        PointerEffectController.shared.applySettings()
    }

    func updatePointerEffectSize(_ value: Double) {
        let clamped = min(max(CGFloat(value), PointerEffectSettings.sizeRange.lowerBound),
                          PointerEffectSettings.sizeRange.upperBound)
        pointerEffectSize = clamped
        Settings.set(Double(clamped), for: .pointerEffectSize)
        PointerEffectController.shared.applySettings()
    }

    func updatePointerEffectIntensity(_ value: Double) {
        let clamped = min(max(value, PointerEffectSettings.intensityRange.lowerBound),
                          PointerEffectSettings.intensityRange.upperBound)
        pointerEffectIntensity = clamped
        Settings.set(clamped, for: .pointerEffectIntensity)
        PointerEffectController.shared.applySettings()
    }

    func updatePointerPulseDuration(_ value: Double) {
        let clamped = min(max(value, PointerEffectSettings.pulseDurationRange.lowerBound),
                          PointerEffectSettings.pulseDurationRange.upperBound)
        pointerPulseDuration = clamped
        Settings.set(clamped, for: .pointerPulseDuration)
        PointerEffectController.shared.applySettings()
    }

    func updatePointerPresentationMinutes(_ value: Int) {
        let clamped = min(max(value, PointerEffectSettings.presentationMinutesRange.lowerBound),
                          PointerEffectSettings.presentationMinutesRange.upperBound)
        pointerPresentationMinutes = clamped
        if clamped > PointerEffectSettings.unlimitedPresentationMinutes {
            pointerFinitePresentationMinutes = clamped
        }
        Settings.set(clamped, for: .pointerPresentationMinutes)
        PointerEffectController.shared.applySettings()
    }

    func updatePointerParticleCount(_ value: Int) {
        let clamped = PointerParticles.clampedCount(value)
        pointerParticleCount = clamped
        Settings.set(clamped, for: .pointerParticleCount)
        PointerEffectController.shared.applySettings()
    }

    func updatePointerParticleSize(_ value: Double) {
        let clamped = PointerParticles.clampedSize(CGFloat(value))
        pointerParticleSize = clamped
        Settings.set(Double(clamped), for: .pointerParticleSize)
        PointerEffectController.shared.applySettings()
    }

    func updatePointerOrbitCount(_ value: Int) {
        let clamped = PointerOrbit.clampedCount(value)
        pointerOrbitCount = clamped
        Settings.set(clamped, for: .pointerOrbitCount)
        PointerEffectController.shared.applySettings()
    }

    func updatePointerOrbitDotSize(_ value: Double) {
        let clamped = PointerOrbit.clampedSize(CGFloat(value))
        pointerOrbitDotSize = clamped
        Settings.set(Double(clamped), for: .pointerOrbitDotSize)
        PointerEffectController.shared.applySettings()
    }

    func updatePointerEffectsInCaptures(_ value: Bool) {
        pointerEffectsInCaptures = value
        Settings.set(value, for: .pointerEffectsInCaptures)
        PointerEffectController.shared.applySettings()
    }

    func updatePointerClickRipple(_ value: Bool) {
        pointerClickRipple = value
        Settings.set(value, for: .pointerClickRipple)
        PointerEffectController.shared.applySettings()
    }

    /// The factory reset's pointer half. One write per key and one settings
    /// refresh, so six sliders do not rebuild the surfaces six times.
    func resetPointerEffects() {
        pointerEffectStyle = PointerEffectSettings.defaultStyle
        pointerEffectSize = PointerEffectSettings.defaultSize
        pointerEffectIntensity = PointerEffectSettings.defaultIntensity
        pointerPulseDuration = PointerEffectSettings.defaultPulseDuration
        pointerPresentationMinutes = PointerEffectSettings.defaultPresentationMinutes
        pointerFinitePresentationMinutes = PointerEffectSettings.defaultPresentationMinutes
        pointerEffectsInCaptures = PointerEffectSettings.defaultIncludesInCaptures
        pointerClickRipple = PointerEffectSettings.defaultClickRipple
        pointerParticleCount = PointerEffectSettings.defaultParticleCount
        pointerParticleSize = PointerEffectSettings.defaultParticleSize
        pointerOrbitCount = PointerEffectSettings.defaultOrbitCount
        pointerOrbitDotSize = PointerEffectSettings.defaultOrbitDotSize
        Settings.set(PointerEffectSettings.defaultStyle.rawValue, for: .pointerEffectStyle)
        Settings.set(Double(PointerEffectSettings.defaultSize), for: .pointerEffectSize)
        Settings.set(PointerEffectSettings.defaultIntensity, for: .pointerEffectIntensity)
        Settings.set(PointerEffectSettings.defaultPulseDuration, for: .pointerPulseDuration)
        Settings.set(PointerEffectSettings.defaultPresentationMinutes,
                     for: .pointerPresentationMinutes)
        Settings.set(PointerEffectSettings.defaultIncludesInCaptures,
                     for: .pointerEffectsInCaptures)
        Settings.set(PointerEffectSettings.defaultClickRipple, for: .pointerClickRipple)
        Settings.set(PointerEffectSettings.defaultParticleCount, for: .pointerParticleCount)
        Settings.set(Double(PointerEffectSettings.defaultParticleSize),
                     for: .pointerParticleSize)
        Settings.set(PointerEffectSettings.defaultOrbitCount, for: .pointerOrbitCount)
        Settings.set(Double(PointerEffectSettings.defaultOrbitDotSize),
                     for: .pointerOrbitDotSize)
        PointerEffectController.shared.applySettings()
    }

    func updateChecklistVisible(_ value: Bool) {
        checklistVisible = value
        Settings.set(value, for: .checklistVisible)
        ChecklistController.shared.applySettings()
    }

    func updateChecklistOpacity(_ value: Double) {
        let clamped = ChecklistSettings.clampedOpacity(value)
        checklistOpacity = clamped
        Settings.set(clamped, for: .checklistOpacity)
        ChecklistController.shared.applySettings()
    }

    func updateChecklistWidth(_ value: Double) {
        let clamped = ChecklistSettings.clampedWidth(value)
        checklistWidth = clamped
        Settings.set(clamped, for: .checklistWidth)
        ChecklistController.shared.applySettings()
    }

    func updateChecklistPosition(_ value: HUDPosition) {
        checklistPosition = value
        Settings.set(value.rawValue, for: .checklistPosition)
        ChecklistController.shared.applySettings()
    }

    func updateChecklistScreen(_ value: PaletteScreenLocation) {
        checklistScreen = value
        Settings.set(value.rawValue, for: .checklistScreen)
        ChecklistController.shared.applySettings()
    }

    func updateTimerOverlayVisible(_ value: Bool) {
        timerOverlayVisible = value
        Settings.set(value, for: .timerOverlayVisible)
        TimerController.shared.applySettings()
    }

    func updateTimerOverlayOpacity(_ value: Double) {
        let clamped = TimerSettings.clampedOpacity(value)
        timerOverlayOpacity = clamped
        Settings.set(clamped, for: .timerOverlayOpacity)
        TimerController.shared.applySettings()
    }

    func updateTimerOverlayPosition(_ value: HUDPosition) {
        timerOverlayPosition = value
        Settings.set(value.rawValue, for: .timerOverlayPosition)
        TimerController.shared.applySettings()
    }

    func updateTimerOverlayScreen(_ value: PaletteScreenLocation) {
        timerOverlayScreen = value
        Settings.set(value.rawValue, for: .timerOverlayScreen)
        TimerController.shared.applySettings()
    }

    func updateScreenshotCopyToClipboard(_ value: Bool) {
        screenshotCopyToClipboard = value
        Settings.set(value, for: .screenshotCopyToClipboard)
    }

    func updateScreenshotSavedNotice(_ value: Bool) {
        screenshotSavedNotice = value
        Settings.set(value, for: .screenshotSavedNotice)
        ScreenshotCaptureWatcher.shared.applySettings()
    }

    func updateRecordingIncludesAudio(_ value: Bool) {
        recordingIncludesAudio = value
        Settings.set(value, for: .recordingIncludesAudio)
    }

    func updateTimerSoundEnabled(_ value: Bool) {
        timerSoundEnabled = value
        Settings.set(value, for: .timerSoundEnabled)
    }

    func updateTimerSoundName(_ value: String) {
        let resolved = TimerSettings.resolvedSound(value)
        timerSoundName = resolved
        Settings.set(resolved, for: .timerSoundName)
    }

    func updateShelfShakeEnabled(_ value: Bool) {
        shelfShakeEnabled = value
        Settings.set(value, for: .shelfShakeEnabled)
    }

    func updateShelfShakeSensitivity(_ value: ShelfShakeSensitivity) {
        shelfShakeSensitivity = value
        Settings.set(value.rawValue, for: .shelfShakeSensitivity)
    }

    /// Comma- or newline-separated bundle identifiers.
    func updateShelfExcludedApps(_ text: String) {
        let values = text
            .split(whereSeparator: { $0 == "," || $0 == ";" || $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.isEmpty == false }
        var unique: [String] = []
        for value in values where unique.contains(where: {
            $0.caseInsensitiveCompare(value) == .orderedSame
        }) == false {
            unique.append(value)
        }
        shelfExcludedApps = unique
        UserDefaults.standard.set(unique, forKey: SettingsKey.shelfExcludedApps.rawValue)
    }

    func isShelfExcluded(bundleId: String?) -> Bool {
        guard let bundleId else { return false }
        return shelfExcludedApps.contains {
            $0.caseInsensitiveCompare(bundleId) == .orderedSame
        }
    }

    func updateLayoutPrior(_ value: Double, for kind: WindowKind) {
        let clamped = min(max(value, 0.5), 2.0)
        guard layoutPriors[kind] != clamped else { return }
        layoutPriors[kind] = clamped
        let stored = Dictionary(uniqueKeysWithValues: layoutPriors.map {
            ($0.key.rawValue, $0.value)
        })
        UserDefaults.standard.set(stored, forKey: SettingsKey.layoutPriors.rawValue)
    }

    /// Turns the macOS "hold ⌥ to tile" setting on/off (writes the system
    /// preference) and mirrors it in our observable state.
    func updateMacOSTiling(_ enabled: Bool) {
        // A manual choice takes precedence over the automatic preference
        // restoration associated with drag-from-anywhere.
        Settings.set(false, for: .dragFromAnywhereRestoresMacOSTiling)
        setMacOSTilingPreference(enabled)
    }

    private func setMacOSTilingPreference(_ enabled: Bool) {
        MacOSTiling.optionDragEnabled = enabled
        macOSTilingEnabled = enabled
    }

    /// Re-reads the macOS setting (e.g. after it was changed in System Settings).
    func refreshMacOSTiling() {
        macOSTilingEnabled = MacOSTiling.optionDragEnabled
    }

    /// What a factory reset clears (T23). The settings are always part of it —
    /// that is what the reset is — while the data that is **not** a setting is a
    /// tick the user makes in the confirmation. What a future panel keeps adds
    /// its own case here and its own tick there: notes (T20), the clipboard
    /// history (T21), the dropzones (T44).
    struct ResetScope: OptionSet {
        let rawValue: Int
        static let settings = ResetScope(rawValue: 1 << 0)
        /// The window groups, with their members and the arrangement remembered
        /// for them: the user's data, not a setting.
        static let groups = ResetScope(rawValue: 1 << 1)
        /// The notes and their drafts (T20).
        static let notes = ResetScope(rawValue: 1 << 2)
        /// The in-memory clipboard history (T21).
        static let clipboard = ResetScope(rawValue: 1 << 3)
        /// The dropzone commands (T44). A file written by a newer version is
        /// left alone.
        static let dropzones = ResetScope(rawValue: 1 << 4)
    }

    /// Restores the settings to their default values, going through the same
    /// update methods as the individual controls so all side effects (the open
    /// palette, the overlay) follow.
    ///
    /// Onboarding (`setupCompleted`) is deliberately kept, so the reset does not
    /// send the user back through the first-run flow, and the macOS ⌥-tiling
    /// preference is left alone: it is a system-wide setting, not one of ours.
    /// The window groups go only when `scope` asks for them (T23): they are the
    /// user's data, and the round starts by taking the scene on screen apart —
    /// otherwise the windows it had put away would stay hidden with no group
    /// left to bring them back.
    func resetToDefaults(scope: ResetScope = .settings) {
        if scope.contains(.notes) {
            MainActor.assumeIsolated { NotesHelperLauncher.shared.deleteAllNotes() }
        }
        if scope.contains(.clipboard) {
            MainActor.assumeIsolated { ClipboardHistory.shared.clear(includingPins: true) }
        }
        if scope.contains(.dropzones) {
            let removed = DropzoneStore().remove()
            MainActor.assumeIsolated {
                DropzoneCoordinator.shared.reload()
                if removed {
                    NotificationCenter.default.post(name: .makiDeskDropzonesReset, object: nil)
                }
            }
        }
        if scope.contains(.groups), !groups.isEmpty {
            leaveScene()
            sceneUndo = nil
            groups.removeAll()
            groupStore.save([])
        }
        guard scope.contains(.settings) else { return }
        updateGap(12)
        updateMiniMapVisibility(true)
        updateShowPreview(true)
        updateUtilityBarEnabled(true)
        updateUtilityBarHeight(Int(UtilityBarModel.defaultHeight))
        updateUtilityBarLabels(.auto)
        resetBarConfiguration()
        updateOCRFastRecognition(false)
        updateOCRLanguageCorrection(true)
        updateMiniMapPosition(.topRight)
        updateTheme("mocha")
        updateOverlayScale(1.0)
        updateOverlayOpacity(0.94)
        updatePaletteMaxCardWidth(250)
        updatePaletteColumns(0)
        updatePaletteCardSizeFollowsCount(false)
        updatePaletteOpacity(0.9)
        updatePaletteTintedCards(true)
        updatePaletteFullScreen(false)
        updatePaletteScreenLocation(.focusedWindow)
        updatePaletteGroupsVisibility(true)
        updatePaletteEmptyGroups(true)
        updateGroupAnnouncements(true)
        updateDragActivator(.option)
        updateDragFromAnywhereEnabled(false)
        updateDragEnabled(true)
        updateLayoutAsksFirst(true)
        layoutPriors = LayoutAdvisor.defaultPriors
        UserDefaults.standard.removeObject(forKey: SettingsKey.layoutPriors.rawValue)
        updateShelfShakeEnabled(true)
        updateShelfShakeSensitivity(.medium)
        updateShelfExcludedApps("")
        updateAnimationsEnabled(true)
        updateAnimationDuration(0.22)
        updateFocusBorderEnabled(true)
        updateFocusBorderWidth(FocusBorder.defaultWidth)
        updateFocusDimEnabled(false, announce: false)
        updateFocusDimOpacity(FocusDim.defaultOpacity)
        updateFocusDimFade(FocusDim.defaultFade)
        updateFocusDimColour(.black)
        updateFocusDimSource(.window)
        updateFocusDimDisplayMode(.independent)
        updateFocusDimDesktopDims(false)
        updateFocusDimStopsOnAppChange(false)
        resetPointerEffects()
        updateChecklistVisible(false)
        updateChecklistOpacity(ChecklistSettings.defaultOpacity)
        updateChecklistWidth(ChecklistSettings.defaultWidth)
        updateChecklistPosition(ChecklistSettings.defaultPosition)
        updateChecklistScreen(ChecklistSettings.defaultScreen)
        updateTimerOverlayVisible(true)
        updateTimerOverlayOpacity(TimerSettings.defaultOpacity)
        updateTimerOverlayPosition(TimerSettings.defaultPosition)
        updateTimerOverlayScreen(TimerSettings.defaultScreen)
        updateTimerSoundEnabled(true)
        updateTimerSoundName(TimerSettings.defaultSound)
        updateScreenshotCopyToClipboard(true)
        updateScreenshotSavedNotice(false)
        // The menu-bar figure and the CPU watch are settings too.
        SystemMonitor.shared.resetToDefaults()
        // A remapped shortcut is settings too: put the table back and drop the
        // file. A file from a newer version stays untouched (T53).
        let shortcutStore = ShortcutStore()
        if shortcutStore.load().canSave {
            _ = shortcutStore.remove()
            shortcutBindings = .defaults
            shortcutFileState = shortcutStore.load().state
            shortcutLoadReport = ShortcutLoadReport()
            shortcutManager?.reload(.defaults)
            shortcutsRegistered = shortcutManager?.registeredCount ?? 0
            shortcutsBlocked = shortcutManager?.failedCount ?? 0
        }
    }

    /// Frame of the overlay at its configured position (for placement math).
    var overlayFrame: CGRect {
        let size = CGSize(width: 320 * overlayScale, height: 220 * overlayScale)
        guard let screen = NSScreen.main else { return CGRect(origin: .zero, size: size) }
        return CGRect(origin: miniMapPosition.origin(size: size, in: screen.visibleFrame), size: size)
    }

    func completeSetup() {
        setupCompleted = true
        UserDefaults.standard.set(true, forKey: SettingsKey.setupCompleted.rawValue)
    }

    func openSettings() {
        SettingsController.shared.show()
    }

    /// Brings the Settings window to the front and gives this accessory app the
    /// keyboard focus, without touching auxiliary windows.
    func bringSettingsToFront() {
        SettingsController.shared.show()
    }

    // MARK: - Shortcuts

    func applyShortcut(_ action: WindowController.ShortcutAction) {
        // Opening Notes is an app activation and does not need Accessibility.
        if action == .openNotes {
            MainActor.assumeIsolated { NotesHelperLauncher.shared.open() }
            return
        }
        if action == .toggleShelf {
            MainActor.assumeIsolated { ShelfController.shared.toggle() }
            return
        }
        // OCR reads the screen with Screen Recording; it must work without
        // Accessibility, like the panels (T41).
        if action == .recognizeText {
            TextRecognitionController.shared.recognizeArea(
                options: textRecognitionOptions,
                output: ocrOutput,
                reveal: ocrRevealHistory
            )
            return
        }
        // The colour picker reads one pixel the same way (T36).
        // The annotated screenshot captures the screen; like OCR it needs
        // Screen Recording, not Accessibility (T40).
        if action == .captureScreenshot {
            ScreenshotAnnotationController.shared.capture()
            return
        }
        if action == .captureWindow {
            ScreenshotAnnotationController.shared.captureWindow()
            return
        }
        if action == .captureScreen {
            ScreenshotAnnotationController.shared.captureScreen()
            return
        }
        if action == .recordArea {
            ScreenRecordingController.shared.toggle()
            return
        }
        if action == .sampleColor {
            ColorSamplerController.shared.sample()
            return
        }
        // Measuring reads no pixels at all: no permission required (T39).
        if action == .measureArea {
            MeasureController.shared.start()
            return
        }
        // Utility windows and presentation toggles need no Accessibility (T53).
        switch action {
        case .openSettings:
            NSApp.activate()
            SettingsController.shared.show()
            return
        case .openKeyboardShortcuts:
            ShortcutsWindowController.shared.show()
            return
        case .openScreenshots:
            ScreenshotLibraryController.shared.show()
            return
        case .openPorts:
            PortsWindowController.shared.show()
            return
        case .runCommand:
            CommandBoxController.shared.show()
            return
        case .toggleFocusBorder:
            updateFocusBorderEnabled(!focusBorderEnabled)
            return
        case .toggleFocusDim:
            updateFocusDimEnabled(!focusDimEnabled)
            return
        case .toggleChecklist:
            updateChecklistVisible(!checklistVisible)
            return
        case .toggleUtilityBar:
            UtilityBarController.shared.toggle()
            return
        case .openTerminal:
            TerminalController.shared.open()
            return
        case .toggleTerminalQuake:
            TerminalController.shared.toggleQuake()
            return
        case .openDocker:
            DockerController.shared.open()
            return
        case .openBrowser:
            BrowserLauncher.shared.open()
            return
        case .newTimer:
            TimerInputController.shared.show()
            return
        case .toggleMiniMap:
            updateMiniMapVisibility(!showMiniMap)
            return
        case .locatePointer:
            PointerEffectController.shared.pulse()
            return
        case .togglePointerEffects:
            PointerEffectController.shared.togglePresentation()
            return
        case .leaveGroup:
            leaveGroup()
            return
        default:
            break
        }
        let trusted = AXIsProcessTrusted()
        accessibilityTrusted = trusted
        guard trusted else {
            status = "Accessibility not granted · open Settings"
            scheduleTrustPoll()
            return
        }
        switch action {
        case .clipboardHistory:
            MainActor.assumeIsolated { ClipboardController.shared.toggle() }
            return
        case .switchWindows:
            WindowPalette.shared.show(store: self, mode: .browse, backwards: false)
            return
        case .switchWindowsBack:
            WindowPalette.shared.show(store: self, mode: .browse, backwards: true)
            return
        case .searchWindows:
            // While the palette is open the Carbon hot key has already eaten
            // the key event, so the palette's own space handling can never run;
            // hand the press over rather than re-opening in search mode.
            if WindowPalette.shared.isVisible {
                WindowPalette.shared.handleSpaceHotKey()
                return
            }
            WindowPalette.shared.show(store: self, mode: .search)
            return
        case let .assignToGroup(slot):
            toggleGroupMembership(slot: slot)
            return
        case let .recallGroup(slot):
            recallGroup(slot: slot)
            return
        case .peekDesignate:
            togglePeekDesignation()
            return
        case .putAwayFront:
            putAwayFrontWindow()
            return
        case .showEverything:
            showEverything()
            return
        case .undoStep:
            undoScene()
            return
        case .focusSelection:
            focus(on: lastLayoutSelection)
            return
        case .clearPeek:
            clearPeek()
            return
        case .applySuggestedLayout:
            if pendingLayout != nil { acceptPendingLayout() }
            else { status = "No suggested layout to apply" }
            return
        case .gridLayout:
            tileOnScreen(gap: gap)
            return
        case .spiralLayout:
            autoLayout()
            return
        case .suggestLayout:
            suggestLayout()
            return
        case .contentLayout:
            contentLayout()
            return
        default:
            break
        }
        guard let target = WindowController.frontmostWindow() else {
            status = "No controllable frontmost window"
            return
        }
        applyTiling(action, to: target)
    }

    /// Places the frontmost window on the screen. Positions never depend on the
    /// other windows, so a command is never blocked by an overlap.
    private func applyTiling(_ action: WindowController.ShortcutAction, to target: WindowController.WindowInfo) {
        if action == .toggleFullScreen {
            let on = !WindowController.isFullScreen(target.element)
            if WindowController.setFullScreen(on, for: target.element) {
                status = "\(target.appName) · \(on ? "full screen" : "windowed")"
            } else {
                status = "⚠︎ \(target.appName) · full screen not available"
            }
            return
        }
        if action == .minimize {
            setMinimized(true, target: target)
            focusNextStack(after: target)
            return
        }

        // Some windows (panels, dialogs, some Electron apps) refuse geometry
        // changes; report that instead of doing nothing (B10).
        let capabilities = WindowController.capabilities(of: target.element)
        guard capabilities.resizable else {
            status = "⚠︎ \(target.appName) · this window cannot be resized"
            return
        }

        // `target` was just read from the focused AX window above. Do not
        // invalidate and rediscover every window here: that global AX scan can
        // block the hotkey for seconds. `applyFrame` updates the local model for
        // this window, and WindowIndex notifications keep other changes fresh.
        // AX may still expose the previous frame while an earlier keyboard
        // command is queued. Continue the ladder from the latest requested
        // frame so rapid key presses do not repeat a step.
        // A preview still up for another window is applied before this command
        // starts its own, so a held chord never leaves a window unmoved.
        if let previewing = keyboardPreview.session,
           animationKey(for: previewing.target) != animationKey(for: target) {
            commitKeyboardPreview(keyboardPreview.end())
        }
        // The next press continues from the preview, not from the window's
        // current frame: the window itself moves only when the keys are released.
        var tilingTarget = targetWithPendingFrame(target)
        if let previewFrame = keyboardPreview.previewFrame(for: target, key: { self.animationKey(for: $0) }) {
            tilingTarget.frame = previewFrame
        }
        let screen = WindowController.screen(forAXFrame: tilingTarget.frame)
        let gapHalf = gap / 2
        let visible = WindowController.axVisibleFrame(for: screen)
        let area = visible
        let current = tilingTarget.frame.insetBy(dx: -gapHalf, dy: -gapHalf)
        let targetLimits = limits(for: target)

        // Both arrows of a pair, held at once with ⌃⌥: the full extent of that
        // axis, with the other dimension left as it is (S03).
        if let axis = ArrowChord.axis(for: action, bindings: shortcutBindings) {
            let logical = TilingEngine.fullSpan(of: current, in: area, axis: axis)
            previewKeyboardFrame(TilingEngine.gapInset(logical, gap: CGFloat(gap)), of: target,
                                 reason: axis == .horizontal ? "full width" : "full height")
            return
        }

        if let outcome = ladderStep(action, area: area, current: current,
                                    minimum: targetLimits.minimum) {
            // Arrow commands are discrete steps: the preview is shown now and the
            // frame is applied once, when the chord's keys are released.
            switch outcome {
            case .frame(let logical):
                previewKeyboardFrame(TilingEngine.gapInset(logical, gap: CGFloat(gap)), of: target,
                                     reason: CommandRouter.label(for: action))
            case .minimize:
                keyboardPreview.update(target: target, pending: .minimize)
            case .screenBoundary(let direction, let fallback):
                if let frame = frameOnAdjacentScreen(from: tilingTarget.frame, direction: direction) {
                    // Keep the preview on one display throughout the move. An
                    // interpolated frame straddles monitors, so the next arrow
                    // event can classify it against the wrong screen.
                    previewKeyboardFrame(frame, of: target, reason: "moved to adjacent display")
                } else if let fallback {
                    previewKeyboardFrame(TilingEngine.gapInset(fallback, gap: CGFloat(gap)),
                                         of: target, reason: CommandRouter.label(for: action),
                                         retry: false)
                } else {
                    keyboardPreview.update(target: target, pending: .minimize)
                }
            }
            return
        }

        guard let logical = CommandRouter.logicalFrame(for: action, area: area, current: current) else { return }
        previewKeyboardFrame(TilingEngine.gapInset(logical, gap: CGFloat(gap)), of: target,
                             reason: CommandRouter.label(for: action))
    }

    /// Keyboard commands go through `KeyboardFramePreview`: the frame is shown
    /// and applied once the chord is released.
    @ObservationIgnored
    private lazy var keyboardPreview: KeyboardFramePreview = {
        let preview = KeyboardFramePreview()
        preview.onRelease = { [weak self] in
            guard let self else { return }
            self.commitKeyboardPreview(self.keyboardPreview.end())
        }
        return preview
    }()

    private func previewKeyboardFrame(_ frame: CGRect, of target: WindowController.WindowInfo,
                                      reason: String, retry: Bool = true) {
        let visible = WindowController.axVisibleFrame(for: WindowController.screen(forAXFrame: frame))
        // The ladder raises a state to the app's minimum, so a frame at that
        // minimum (less the gap, which is inset from the rendered frame) means
        // the app is the reason the window cannot be smaller.
        let minimum = limits(for: target).minimum
        let inset = CGFloat(gap)
        let limited = (minimum.width > 0 && frame.width <= minimum.width - inset + 2)
            || (minimum.height > 0 && frame.height <= minimum.height - inset + 2)
        let info = FramePreviewInfo(
            size: frame.size,
            share: CGSize(width: visible.width > 0 ? frame.width / visible.width : 0,
                          height: visible.height > 0 ? frame.height / visible.height : 0),
            limitedByApp: limited)
        keyboardPreview.update(target: target,
                               pending: .frame(frame, reason: reason, retry: retry),
                               info: info)
    }

    /// Applies what a keyboard preview was left on.
    private func commitKeyboardPreview(_ ended: KeyboardFramePreview.Session?) {
        guard let ended else { return }
        switch ended.pending {
        case .frame(let frame, let reason, let retry):
            applyFrame(frame, to: ended.target, reason: reason, animate: false,
                       retryOnMismatch: retry)
        case .minimize:
            setMinimized(true, target: ended.target)
        }
    }

    private enum LadderOutcome {
        case frame(CGRect)
        case minimize
        case screenBoundary(ScreenDirection, fallback: CGRect?)
    }

    private enum ScreenDirection: Equatable { case left, right, up, down }

    /// Steps the ladder one position. Beyond an edge state the caller can move
    /// to a neighboring display, falling back to the previous clamp/minimize
    /// behavior when no display exists in that direction.
    private func ladderStep(
        _ action: WindowController.ShortcutAction,
        area: CGRect,
        current: CGRect,
        minimum: CGSize
    ) -> LadderOutcome? {
        guard let (axis, direction) = CommandRouter.axisAndDirection(for: action) else { return nil }
        let orthogonal = orthogonalRange(of: current, axis: axis)
        let states = TilingEngine.ladderRects(area: area, axis: axis, orthogonal: orthogonal,
                                              minimum: minimum)
        let slot = TilingEngine.slot(of: current, area: area, axis: axis, states: states,
                                     minimumHeight: max(TilingEngine.minimumHeight,
                                                        minimum.height))
        let next = TilingEngine.advancing(slot, by: direction, states: states)
        switch next {
        case .beforeStart:
            switch axis {
            case .horizontal: return .screenBoundary(.left, fallback: states[0])
            case .vertical:
                return .screenBoundary(.up, fallback: minHeightRect(
                    area: area, orthogonal: orthogonal, minimum: minimum.height))
            }
        case .afterEnd:
            switch axis {
            case .horizontal:
                return .screenBoundary(.right, fallback: states[states.count - 1])
            case .vertical: return .screenBoundary(.down, fallback: nil)
            }
        case .step(let index):
            return .frame(states[index])
        }
    }

    /// Finds the nearest display in the requested direction and preserves the
    /// current size when it fits, so a constrained app can move without first
    /// accepting a resize.
    private func frameOnAdjacentScreen(from frame: CGRect, direction: ScreenDirection) -> CGRect? {
        let screens = NSScreen.screens.map { (screen: $0, frame: WindowController.axVisibleFrame(for: $0)) }
        guard let source = screens.max(by: { lhs, rhs in
            let left = lhs.frame.intersection(frame)
            let right = rhs.frame.intersection(frame)
            return left.width * left.height < right.width * right.height
        }) else { return nil }

        func directionalGap(_ candidate: CGRect) -> CGFloat? {
            switch direction {
            case .left where candidate.maxX <= source.frame.minX:
                return source.frame.minX - candidate.maxX
            case .right where candidate.minX >= source.frame.maxX:
                return candidate.minX - source.frame.maxX
            case .up where candidate.maxY <= source.frame.minY:
                return source.frame.minY - candidate.maxY
            case .down where candidate.minY >= source.frame.maxY:
                return candidate.minY - source.frame.maxY
            default:
                return nil
            }
        }
        func orthogonalDistance(_ candidate: CGRect) -> CGFloat {
            switch direction {
            case .left, .right:
                if candidate.maxY < frame.minY { return frame.minY - candidate.maxY }
                if candidate.minY > frame.maxY { return candidate.minY - frame.maxY }
            case .up, .down:
                if candidate.maxX < frame.minX { return frame.minX - candidate.maxX }
                if candidate.minX > frame.maxX { return candidate.minX - frame.maxX }
            }
            return 0
        }

        guard let destination = screens
            .filter({ $0.screen != source.screen })
            .compactMap({ item -> (CGRect, CGFloat, CGFloat)? in
                guard let gap = directionalGap(item.frame) else { return nil }
                return (item.frame, gap, orthogonalDistance(item.frame))
            })
            .min(by: { lhs, rhs in
                lhs.1 == rhs.1 ? lhs.2 < rhs.2 : lhs.1 < rhs.1
            })?.0 else { return nil }

        let size = TilingEngine.sizeFitting(frame.size, in: destination)
        let width = size.width
        let height = size.height
        var x = min(max(frame.minX, destination.minX), destination.maxX - width)
        var y = min(max(frame.minY, destination.minY), destination.maxY - height)
        switch direction {
        case .left: x = destination.maxX - width
        case .right: x = destination.minX
        case .up: y = destination.maxY - height
        case .down: y = destination.minY
        }
        return CGRect(x: x, y: y, width: width, height: height)
    }

    private func minHeightRect(area: CGRect, orthogonal: ClosedRange<CGFloat>,
                               minimum: CGFloat) -> CGRect {
        let height = min(max(TilingEngine.minimumHeight, minimum), area.height)
        return CGRect(x: orthogonal.lowerBound, y: area.minY,
                      width: orthogonal.upperBound - orthogonal.lowerBound, height: height)
    }

    private func orthogonalRange(of rect: CGRect, axis: TilingEngine.Axis) -> ClosedRange<CGFloat> {
        switch axis {
        case .horizontal: return rect.minY...rect.maxY
        case .vertical: return rect.minX...rect.maxX
        }
    }


    /// Focuses the next window behind `target` in the stacking order.
    private func focusNextStack(after target: WindowController.WindowInfo) {
        let all = WindowIndex.shared.snapshot()
        guard !all.isEmpty else { return }
        let next: WindowController.WindowInfo
        if let index = all.firstIndex(where: { $0.id == target.id }) {
            next = all[(index + 1) % all.count]
        } else {
            next = all[0]
        }
        guard next.id != target.id else { return }
        NSRunningApplication(processIdentifier: next.pid)?.activate()
        WindowController.raise(next.element)
        WindowController.focus(next.element)
    }

    // MARK: - The single frame-application path (A4)

    /// Applies a frame to a window in one place: the AX element, the model, the
    /// overlay and the on-screen feedback all move together. Every path —
    /// keyboard ladder, regions, auto layout and Ctrl+Opt+drag — uses this.
    ///
    /// The write is verified, but a difference is classified instead of being
    /// blindly retried (`FrameMismatch`): an app that rounded its size is
    /// accepted, an app that kept its size at the target position gets one
    /// size-first retry, and an app that chose its own frame is reported once.
    /// The floor it showed is remembered for the next command. A full-screen
    /// window is left alone: it has no frame of ours to set.
    func applyFrame(_ frame: CGRect, to target: WindowController.WindowInfo, reason: String,
                    animate: Bool = true, retryOnMismatch: Bool = true,
                    partOfLayout: Bool = false,
                    completion: (@MainActor (FrameOutcome) -> Void)? = nil) {
        // A command that moves one window is a newer intention than a layout
        // still collecting its answers; its verdict must not overwrite this.
        if partOfLayout == false { cancelActiveLayoutRun() }
        guard !WindowController.isFullScreen(target.element) else {
            status = "\(target.appName) · full screen, left alone"
            completion?(.refused(nil))
            return
        }
        contentAnalysisTask?.cancel()
        let adjusted = frame.integral
        let previous = target.frame
        frameCommandEpoch &+= 1
        if let entry = matchingIndex(for: target) {
            windows[entry].x = adjusted.minX
            windows[entry].y = adjusted.minY
            windows[entry].width = adjusted.width
            windows[entry].height = adjusted.height
        }
        // The group arrangement is recorded after the readback, with the frame
        // the app actually took. Recording the intended frame here would make a
        // group remember a layout the screen never had.
        // One generation per window per command: a re-read or a retry that
        // belongs to an older command is dropped instead of writing over a
        // newer one, so a command can never make a window dance (T27).
        let key = animationKey(for: target)
        let generation = (frameGenerations[key] ?? 0) + 1
        frameGenerations[key] = generation
        pendingFrameTargets[key] = adjusted
        MakiLog.index.notice("frame command window=\(key, privacy: .public) app=\(target.appName, privacy: .public) reason=\(reason, privacy: .public) requested=(\(Int(adjusted.minX)),\(Int(adjusted.minY)),\(Int(adjusted.width)),\(Int(adjusted.height))) generation=\(generation, privacy: .public)")
        let sourceScreen = WindowController.isOnSomeScreen(previous)
            ? WindowController.screen(forAXFrame: previous)
            : nil
        let destinationScreen = WindowController.screen(forAXFrame: adjusted)
        let order = Self.frameWriteOrder(
            for: adjusted, previous: previous,
            sourceArea: sourceScreen.map { WindowController.axVisibleFrame(for: $0) },
            destinationArea: destinationScreen.map { WindowController.axVisibleFrame(for: $0) })
        let settlingDelays = Self.crossesScale(sourceScreen?.backingScaleFactor,
                                               destinationScreen?.backingScaleFactor)
            ? Self.crossScaleSettlingDelays
            : Self.settlingDelays
        let verification = FrameVerification(
            wanted: adjusted, previous: previous, target: target, reason: reason,
            key: key, generation: generation, allowWriteRetry: retryOnMismatch,
            settlingDelays: settlingDelays, completion: completion)
        let finish: @MainActor @Sendable () -> Void = { [weak self] in
            self?.verifyFrame(verification)
        }
        if animate && effectiveAnimationsEnabled && target.pid != Self.ownPID {
            animateFrame(to: adjusted, element: target.element, key: key,
                         generation: generation, completion: finish)
        } else {
            frameTimers[key]?.invalidate()
            frameTimers[key] = nil
            frameLastWritten[key] = nil
            WindowController.setFrameAsync(adjusted, for: target.element, identity: key,
                                           order: order) {
                WindowOutlineController.shared.refreshGeometry(for: target.element, frame: adjusted)
                finish()
            }
        }
    }

    /// The only process whose windows must never be written from a worker
    /// queue: AppKit services its own Accessibility writes on the main thread.
    private static let ownPID = ProcessInfo.processInfo.processIdentifier

    /// Counts frame commands per window, so a re-read or retry belonging to an
    /// older command never writes over a newer one (T27).
    @ObservationIgnored private var frameGenerations: [String: Int] = [:]
    @ObservationIgnored private var pendingFrameTargets: [String: CGRect] = [:]
    /// Size floors and fixed lengths apps have shown. Session-only: a floor
    /// depends on what the window is currently showing.
    @ObservationIgnored private let sizeLimits = WindowSizeLimitMemory()

    private func targetWithPendingFrame(_ target: WindowController.WindowInfo) -> WindowController.WindowInfo {
        var updated = target
        updated.frame = Self.tilingFrame(actual: target.frame,
                                         pending: pendingFrameTargets[animationKey(for: target)])
        return updated
    }

    static func tilingFrame(actual: CGRect, pending: CGRect?) -> CGRect {
        pending ?? actual
    }

    /// How long to wait before re-reading a frame that is still between where
    /// it was and the target. Two reads cover an app that applies the write a
    /// run loop later, without chasing a window that is still animating.
    private static let settlingDelays: [TimeInterval] = [0.12, 0.24]
    /// A hop between a 1x and a 2x display makes the app redraw everything at
    /// the new scale; its frame lands later than on a same-scale move.
    private static let crossScaleSettlingDelays: [TimeInterval] = [0.3, 0.8]
    /// A size-first retry is a real write; give the app a short beat before
    /// judging its answer again.
    private static let sizeRetryDelay: TimeInterval = 0.15
    /// One more read when AX returned nothing. A failed read is not geometry.
    private static let readRetryDelay: TimeInterval = 0.12

    /// The write order for one window. A window that is off-screen may need a
    /// staging origin: its old size at the target origin would hang off the
    /// destination, and the app would clamp the first size write. Everything
    /// else writes the size, moves, and writes the size again; a target bigger
    /// than the source screen moves first, because a size write there would be
    /// clamped by that screen.
    nonisolated static func frameWriteOrder(
        for target: CGRect, previous: CGRect,
        sourceArea: CGRect?, destinationArea: CGRect?
    ) -> WindowController.FrameWriteOrder {
        guard let sourceArea else {
            guard let destinationArea,
                  previous.width <= destinationArea.width + 1,
                  previous.height <= destinationArea.height + 1 else {
                return .positionThenSize
            }
            let oldSizeAtTarget = CGRect(origin: target.origin, size: previous.size)
            let reachable = destinationArea.insetBy(dx: -1, dy: -1)
            guard reachable.contains(oldSizeAtTarget) == false else {
                return .positionThenSize
            }
            let x = min(max(target.minX, destinationArea.minX),
                        destinationArea.maxX - previous.width)
            let y = min(max(target.minY, destinationArea.minY),
                        destinationArea.maxY - previous.height)
            return .staged(staging: CGPoint(x: x, y: y))
        }
        if target.width > sourceArea.width + 1 || target.height > sourceArea.height + 1 {
            return .positionThenSize
        }
        return .sizePositionSize
    }

    /// Whether a move crosses displays with different backing scales.
    nonisolated static func crossesScale(_ source: CGFloat?, _ destination: CGFloat?) -> Bool {
        guard let source, let destination else { return false }
        return abs(source - destination) > 0.01
    }

    /// One command's verification, carried across the re-reads. A value type
    /// so a superseded command cannot mutate the state of a newer one.
    private struct FrameVerification {
        let wanted: CGRect
        /// The frame before the command, as the model knew it. It is what tells
        /// an app that ignored the write from one that chose its own size.
        let previous: CGRect
        let target: WindowController.WindowInfo
        let reason: String
        let key: String
        let generation: Int
        /// False for commands that must never re-write a different frame, such
        /// as the screen-boundary fallback.
        let allowWriteRetry: Bool
        /// The re-read schedule for this command; a cross-scale move gets more
        /// time than a same-screen one.
        let settlingDelays: [TimeInterval]
        /// Called once when the command reaches a verdict. A superseded command
        /// never calls it: the newer command owns the window.
        let completion: (@MainActor (FrameOutcome) -> Void)?
        var settlingReads = 0
        var readFailures = 0
        var writeRetried = false
    }

    /// Reads the frame the app accepted. A newer command owns the window now:
    /// this check is history.
    private func verifyFrame(_ state: FrameVerification) {
        guard frameGenerations[state.key] == state.generation else { return }
        if state.target.pid == Self.ownPID {
            // Reading our own window's frame runs AppKit in-process too, so it
            // stays on the main thread with the write it verifies.
            applyVerification(WindowController.frame(of: state.target.element), state: state)
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let actual = WindowController.frame(of: state.target.element)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.applyVerification(actual, state: state)
            }
        }
    }

    private func applyVerification(_ actual: CGRect?, state: FrameVerification) {
        guard frameGenerations[state.key] == state.generation else { return }
        if let actual {
            WindowIndex.shared.updateFrame(actual, for: state.target.element)
            WindowOutlineController.shared.refreshGeometry(for: state.target.element, frame: actual)
        }

        switch FrameMismatch.classify(wanted: state.wanted, previous: state.previous,
                                      actual: actual) {
        case .accepted:
            finishVerified(actual, state: state, rounded: false)

        case .rounded:
            finishVerified(actual, state: state, rounded: true)

        case .settling:
            guard state.settlingReads < state.settlingDelays.count else {
                finishRefused(actual, state: state, mismatch: .settling)
                return
            }
            var next = state
            let delay = state.settlingDelays[state.settlingReads]
            next.settlingReads += 1

            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.verifyFrame(next)
            }

        case .sizeIgnored:
            // One size-first retry can still help an app that refuses a size
            // while it is being moved. Once the app has proved it keeps that
            // length, another write would only repeat the resize.
            if state.allowWriteRetry, state.writeRetried == false,
               shouldRetrySizeFirst(actual, state: state) {
                // Record only a fixed-length suspect here: the size has not
                // moved yet, which may be a slow app rather than a floor. The
                // retry's answer is the second observation that settles it.
                noteSizeIgnored(actual, state: state)
                var next = state
                next.writeRetried = true
                WindowController.setFrameAsync(state.wanted, for: state.target.element,
                                               identity: state.key, order: .sizeThenPosition) {
                    [weak self] in
                    DispatchQueue.main.asyncAfter(deadline: .now() + Self.sizeRetryDelay) {
                        self?.verifyFrame(next)
                    }
                }
            } else {
                finishRefused(actual, state: state, mismatch: .sizeIgnored)
            }

        case .unreadable:
            guard state.readFailures < 1 else {
                finishRefused(actual, state: state, mismatch: .unreadable)
                return
            }
            var next = state
            next.readFailures += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.readRetryDelay) { [weak self] in
                self?.verifyFrame(next)
            }

        case .refused:
            finishRefused(actual, state: state, mismatch: .refused)
        }
    }

    /// The one retry is not worth it when the readback has already shown a
    /// fixed length for this window, or when the requested size is below a
    /// floor this window already proved.
    private func shouldRetrySizeFirst(_ actual: CGRect?, state: FrameVerification) -> Bool {
        guard let actual, let identity = sizeLimitIdentity(for: state.target) else { return true }
        let limits = sizeLimits.limits(for: identity, bundleId: bundleID(for: state.target.pid))
        if limits.isTooSmall(state.wanted.size, tolerance: FrameMismatch.sizeTolerance) {
            return false
        }
        return sizeLimits.knowsFixed(FixedAxis(axis: .width, length: actual.width),
                                     identity: identity) == false
            && sizeLimits.knowsFixed(FixedAxis(axis: .height, length: actual.height),
                                     identity: identity) == false
    }

    /// Records a fixed-length suspect before the size-first retry. The minimum
    /// itself is learned only from the retry's answer, so a slow app is not
    /// mistaken for a floor after one unmoved read.
    private func noteSizeIgnored(_ actual: CGRect?, state: FrameVerification) {
        guard let actual, let identity = sizeLimitIdentity(for: state.target) else { return }
        _ = sizeLimits.observeRefusal(
            identity: identity, bundleId: bundleID(for: state.target.pid),
            wanted: state.wanted, previous: state.previous, actual: actual,
            recordMinimum: false)
    }

    private func finishVerified(_ actual: CGRect?, state: FrameVerification, rounded: Bool) {
        pendingFrameTargets[state.key] = nil
        let frame = actual ?? state.wanted
        if let actual, let identity = sizeLimitIdentity(for: state.target) {
            let changed = sizeLimits.observeAccepted(
                identity: identity, bundleId: bundleID(for: state.target.pid),
                actual: actual.size)
            if changed { logSizeLimit(identity, action: "lowered") }
        }
        MakiLog.index.notice("frame verified window=\(state.key, privacy: .public) rounded=\(rounded, privacy: .public) actual=(\(Int(frame.minX)),\(Int(frame.minY)),\(Int(frame.width)),\(Int(frame.height)))")
        status = "\(state.target.appName) · \(state.reason)"
        // The agreed frame is the arrangement a group should remember, not the
        // one the command asked for (T15).
        rememberArrangement(frame, for: state.target)
        showMiniMapIfEnabled(for: state.target, frame: frame)
        state.completion?(.accepted(frame))
    }

    private func finishRefused(_ actual: CGRect?, state: FrameVerification,
                               mismatch: FrameMismatch) {
        pendingFrameTargets[state.key] = nil
        if let actual, let identity = sizeLimitIdentity(for: state.target) {
            let learned = sizeLimits.observeRefusal(
                identity: identity, bundleId: bundleID(for: state.target.pid),
                wanted: state.wanted, previous: state.previous, actual: actual)
            if learned { logSizeLimit(identity, action: "learned") }
        }
        let asked = "\(Int(state.wanted.width))×\(Int(state.wanted.height))"
        let got = actual.map { "\(Int($0.width))×\(Int($0.height))" } ?? "nothing"
        let actualOrigin = actual.map { "(\(Int($0.minX)),\(Int($0.minY)))" } ?? "unknown"
        MakiLog.index.error("frame mismatch window=\(state.key, privacy: .public) kind=\(String(describing: mismatch), privacy: .public) requested=(\(Int(state.wanted.minX)),\(Int(state.wanted.minY)),\(asked)) actual=(\(actualOrigin),\(got))")
        status = "⚠︎ \(state.target.appName) · asked \(asked), got \(got)"
        // A refusal still leaves the window somewhere: remember where it is,
        // not the frame it would not take.
        if let actual { rememberArrangement(actual, for: state.target) }
        HUDController.shared.show(HUDMessage.windowKeepsItsSize(
            app: state.target.appName, asked: asked, got: got))
        showMiniMapIfEnabled(for: state.target, frame: actual ?? state.wanted)
        state.completion?(.refused(actual))
    }

    // MARK: - Applying a layout as a set (H03)

    /// One window of a layout command: the frame it should take, and the usable
    /// area of the display it belongs to.
    private struct LayoutTarget {
        let window: WindowController.WindowInfo
        let frame: CGRect
        let area: CGRect
    }

    /// One command's writes in flight, waiting for every window to answer (or
    /// for the deadline) before publishing a single verdict.
    private struct LayoutRun {
        let id: UUID
        let targets: [LayoutTarget]
        let gap: CGFloat
        /// A drift re-apply keeps the original drift window and guard state.
        let preserveDrift: Bool
        let completion: @MainActor (LayoutVerdict) -> Void
        var outcomes: [String: FrameOutcome] = [:]
        var deadline: DispatchWorkItem?
    }

    @ObservationIgnored private var activeLayoutRun: LayoutRun?

    /// The last accepted layout, kept briefly so a window that an app takes back
    /// can be put on its tile again. The window is the point: beyond it, a
    /// different frame is the user's choice, not drift.
    private struct LastLayout {
        let targets: [LayoutTarget]
        let gap: CGFloat
        let until: Date
    }

    @ObservationIgnored private var lastLayout: LastLayout?
    @ObservationIgnored private var layoutDriftStates: [String: LayoutDriftGuard] = [:]
    private static let layoutDriftWindow: TimeInterval = 8
    private static let layoutDriftRecurrence: TimeInterval = 5

    /// The most a layout command waits for its windows to answer. Each window
    /// has its own verification; this is the outer bound, so a window that
    /// never reports cannot hold the verdict forever.
    private static let layoutVerdictDeadline: TimeInterval = 2.0

    /// Applies a layout as one command: every frame is written, every answer is
    /// collected, and the caller gets one verdict. A newer layout supersedes an
    /// older one without publishing its half-finished verdict.
    private func applyLayout(_ targets: [LayoutTarget], reason: String, gap: CGFloat,
                             preserveDrift: Bool = false,
                             completion: @escaping @MainActor (LayoutVerdict) -> Void) {
        activeLayoutRun?.deadline?.cancel()
        activeLayoutRun = nil
        if preserveDrift == false { cancelLayoutDrift() }
        guard targets.isEmpty == false else {
            completion(LayoutVerdict())
            return
        }

        let id = UUID()
        let deadline = DispatchWorkItem { [weak self] in
            self?.finishLayoutRun(id: id, timedOut: true)
        }
        activeLayoutRun = LayoutRun(id: id, targets: targets, gap: gap,
                                    preserveDrift: preserveDrift,
                                    completion: completion, deadline: deadline)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.layoutVerdictDeadline,
                                      execute: deadline)

        for target in targets {
            let key = animationKey(for: target.window)
            applyFrame(target.frame, to: target.window, reason: reason,
                       partOfLayout: true) { [weak self] outcome in
                self?.recordLayoutOutcome(outcome, key: key, runID: id)
            }
        }
    }

    private func cancelActiveLayoutRun() {
        guard let run = activeLayoutRun else {
            cancelLayoutDrift()
            return
        }
        run.deadline?.cancel()
        activeLayoutRun = nil
        cancelLayoutDrift()
    }

    /// Stops watching a layout for drift. A newer command, a drag or a new
    /// layout makes the old intention history.
    private func cancelLayoutDrift() {
        lastLayout = nil
        layoutDriftStates.removeAll()
    }

    /// One geometry notification against the last accepted layout. Two agreeing
    /// drifted readings ask for one re-apply; if the app takes the frame back
    /// again straight away, the guard gives up instead of fighting it.
    private func noteLayoutDrift(key: String?, frame: CGRect) {
        guard let key, displayTransitionActive == false else { return }
        // A press is the user taking the window, not an app drifting it. The
        // whole protection goes: the frame after the release is the user's.
        if NSEvent.pressedMouseButtons & 1 != 0 {
            cancelLayoutDrift()
            return
        }
        guard let layout = lastLayout else { return }
        guard Date() < layout.until else {
            cancelLayoutDrift()
            return
        }
        guard let target = layout.targets.first(where: { animationKey(for: $0.window) == key })
        else { return }

        var guardState = layoutDriftStates[key] ?? LayoutDriftGuard()
        let decision = guardState.note(frame: frame, intended: target.frame, now: Date(),
                                       recurrenceWindow: Self.layoutDriftRecurrence)
        layoutDriftStates[key] = guardState

        switch decision {
        case .reapply:
            applyLayout(layout.targets, reason: "layout drift", gap: layout.gap,
                        preserveDrift: true) { [weak self] verdict in
                self?.status = "Layout drift · reapplied \(verdict.placed) windows"
            }
        case .abandon:
            MakiLog.index.notice("layout drift abandoned window=\(key, privacy: .public)")
            cancelLayoutDrift()
            status = "Layout drift · the app keeps its frame"
        case .idle, .seen:
            break
        }
    }

    private func recordLayoutOutcome(_ outcome: FrameOutcome, key: String, runID: UUID) {
        guard var run = activeLayoutRun, run.id == runID else { return }
        run.outcomes[key] = outcome
        activeLayoutRun = run
        if run.outcomes.count >= run.targets.count {
            finishLayoutRun(id: runID, timedOut: false)
        }
    }

    private func finishLayoutRun(id: UUID, timedOut: Bool) {
        guard let run = activeLayoutRun, run.id == id else { return }
        run.deadline?.cancel()
        activeLayoutRun = nil
        let evaluated = run.targets.map { target in
            (intended: target.frame, area: target.area,
             outcome: run.outcomes[animationKey(for: target.window)] ?? .timedOut)
        }
        let verdict = LayoutVerdict.evaluate(evaluated, gap: run.gap)
        let accepted = run.targets.filter { target in
            if case .accepted = run.outcomes[animationKey(for: target.window)] {
                return true
            }
            return false
        }
        if run.preserveDrift == false {
            lastLayout = accepted.isEmpty ? nil : LastLayout(
                targets: accepted, gap: run.gap,
                until: Date().addingTimeInterval(Self.layoutDriftWindow))
            layoutDriftStates.removeAll()
        }
        if timedOut {
            MakiLog.index.notice("layout verdict deadline windows=\(run.targets.count, privacy: .public) answered=\(run.outcomes.count, privacy: .public)")
        } else {
            MakiLog.index.notice("layout verdict windows=\(run.targets.count, privacy: .public) placed=\(verdict.placed, privacy: .public) refused=\(verdict.refused, privacy: .public) overlaps=\(verdict.overlaps, privacy: .public) gaps=\(verdict.gapErosions, privacy: .public) escapes=\(verdict.escapes, privacy: .public)")
        }
        run.completion(verdict)
    }

    /// The identity the size memory and the frame queue share: the stable
    /// system id, not the transient AX element.
    private func sizeLimitIdentity(for target: WindowController.WindowInfo) -> String? {
        if target.id.isEmpty == false { return target.id }
        guard let index = matchingIndex(for: target) else { return nil }
        return windows[index].systemID
    }

    private func bundleID(for pid: pid_t) -> String? {
        NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
    }

    private func logSizeLimit(_ identity: String, action: String) {
        let limits = sizeLimits.limits(for: identity, bundleId: nil)
        let fixed = limits.fixed.map { "\($0.axis.rawValue):\(Int($0.length))" } ?? "none"
        MakiLog.index.notice("size limit \(action, privacy: .public) window=\(identity, privacy: .public) min=(\(Int(limits.minimum.width)),\(Int(limits.minimum.height))) fixed=\(fixed, privacy: .public)")
    }

    /// The identity the frame write coordinator uses for a model window. It
    /// matches `animationKey(for:)`, so a keyboard animation and a mini-map
    /// drag for the same window serialize on one queue instead of racing.
    private func frameIdentity(for window: WorkspaceWindow) -> String? {
        if let systemID = window.systemID, systemID.isEmpty == false { return systemID }
        guard let element = elements[window.id] else { return nil }
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        return "pid-\(pid)-element-\(CFHash(element))"
    }

    /// Timers are keyed by logical identity, not by the transient AX element
    /// instance, so a repeated command animates one timer per window.
    private func animationKey(for target: WindowController.WindowInfo) -> String {
        target.id.isEmpty
            ? "pid-\(target.pid)-element-\(CFHash(target.element))"
            : target.id
    }

    /// Applies a frame chosen by Ctrl+Opt+drag. The drag works on a raw window
    /// hit (no id), so it is matched back to the model here.
    func applyDraggedFrame(_ frame: CGRect, element: AXUIElement) {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        // The tiling drag is for other applications. Our own panels are placed
        // by their controllers, and an in-process AX write would have to run on
        // the main thread (see `WindowController.isOwnProcess`).
        guard pid != Self.ownPID else { return }
        let target = WindowController.WindowInfo(
            id: "", title: "", appName: appName(for: pid) ?? "Window",
            element: element, frame: frame, pid: pid
        )
        applyFrame(frame, to: target, reason: "dragged")
    }

    func frameCommandRevisionForDrag() -> Int { frameCommandEpoch }

    /// Let the event-tap mouse-up finish the target app's native tracking loop
    /// before writing the final snap frame. This is nonblocking and superseded
    /// by any newer frame command or drag session.
    func applyDraggedFrameAfterNativeDrag(
        _ frame: CGRect,
        element: AXUIElement,
        expectedCommandEpoch: Int,
        gestureIsCurrent: @escaping @MainActor () -> Bool
    ) {
        nativeDragApplyGeneration &+= 1
        let applyGeneration = nativeDragApplyGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                // The native title-bar drag has moved the window by now. Read
                // its actual frame off-main so frame ordering and verification
                // compare the destination with the real post-drag geometry.
                guard let previousFrame = WindowController.frame(of: element) else { return }
                DispatchQueue.main.async { [weak self] in
                    guard let self,
                          self.nativeDragApplyGeneration == applyGeneration,
                          self.frameCommandEpoch == expectedCommandEpoch,
                          gestureIsCurrent() else { return }
                    self.nativeDragApplyGeneration &+= 1
                    self.applyDraggedFrame(frame, element: element, previousFrame: previousFrame)
                }
            }
        }
    }

    private func applyDraggedFrame(_ frame: CGRect, element: AXUIElement,
                                   previousFrame: CGRect) {
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, pid != Self.ownPID else { return }
        let target = WindowController.WindowInfo(
            id: "", title: "", appName: appName(for: pid) ?? "Window",
            element: element, frame: previousFrame, pid: pid
        )
        // The native drag already supplied the visual movement. Apply the
        // final snap directly so applyFrame's screen-aware write order sets
        // both position and size against the true post-drag frame.
        applyFrame(frame, to: target, reason: "dragged", animate: false)
    }

    private func appName(for pid: pid_t) -> String? {
        NSRunningApplication(processIdentifier: pid)?.localizedName
    }

    /// Smoothly animates a window's frame (position + size). Each window has its
    /// own timer, so overlapping animations do not cancel each other, and the
    /// completion is always delivered (A3).
    private func animateFrame(to target: CGRect, element: AXUIElement, key: String,
                              generation: Int, completion: (@MainActor @Sendable () -> Void)? = nil) {
        frameTimers[key]?.invalidate()
        frameTimers[key] = nil
        frameLastWritten[key] = nil
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let handle = SendableAXElement(element: element)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let start = reduceMotion ? nil : WindowController.frame(of: handle.element)
            Task { @MainActor [weak self] in
                guard let self, self.frameGenerations[key] == generation else { return }
                guard !reduceMotion, let start else {
                    WindowController.setFrameAsync(target, for: handle.element, identity: key,
                                                   completion: { completion?() })
                    return
                }
                self.startFrameAnimation(from: start, to: target, element: handle.element,
                                         key: key, completion: completion)
            }
        }
    }

    private func startFrameAnimation(from start: CGRect, to target: CGRect,
                                     element: AXUIElement, key: String,
                                     completion: (@MainActor @Sendable () -> Void)?) {
        let startTime = ProcessInfo.processInfo.systemUptime
        let duration = max(0.08, animationDuration)
        let handle = SendableAXElement(element: element)
        frameLastWritten[key] = start.integral
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            // The timer is scheduled on the main run loop; the animation state
            // and the frame writes belong to the store's main actor.
            MainActor.assumeIsolated {
                let t = min(max((ProcessInfo.processInfo.systemUptime - startTime) / duration, 0), 1)
                let eased = 1 - pow(1 - t, 3)
                let frame = CGRect(
                    x: start.minX + (target.minX - start.minX) * eased,
                    y: start.minY + (target.minY - start.minY) * eased,
                    width: start.width + (target.width - start.width) * eased,
                    height: start.height + (target.height - start.height) * eased
                ).integral
                let previous = self.frameLastWritten[key] ?? start.integral
                if t >= 1 {
                    self.frameTimers[key]?.invalidate()
                    self.frameTimers[key] = nil
                    self.frameLastWritten[key] = nil
                    WindowController.setFrameAsync(target, for: handle.element, identity: key,
                                                   completion: { completion?() })
                } else if frame.origin != previous.origin || frame.size != previous.size {
                    self.frameLastWritten[key] = frame
                    WindowController.setFrameAsync(frame, for: handle.element, identity: key)
                }
            }
        }
        frameTimers[key] = timer
    }

    private func setMinimized(_ minimized: Bool, target: WindowController.WindowInfo) {
        do {
            try WindowController.setMinimized(minimized, for: target.element)
            status = "\(target.appName) · \(minimized ? "minimized" : "restored")"
        } catch {
            status = "⚠︎ \(target.appName) · \(error.localizedDescription)"
        }
    }

    /// Finds the model entry for a freshly discovered window: by stable system id
    /// first, then by the AX element itself, then by title (A2).
    func matchingIndex(for target: WindowController.WindowInfo) -> Int? {
        if let index = windows.firstIndex(where: { $0.systemID == target.id }) { return index }
        for (index, window) in windows.enumerated() {
            if let element = elements[window.id], CFEqual(element, target.element) { return index }
        }
        return windows.firstIndex { $0.appName == target.appName && $0.title == target.title }
    }

    // MARK: - Discovery

    @ObservationIgnored private var inventoryCommandDepth = 0

    /// Recursive entry after the refresh executes the command synchronously
    /// against that published snapshot. A newer frame command cancels the wait.
    private func deferUntilFreshInventory(_ action: @escaping () -> Void) -> Bool {
        guard inventoryCommandDepth == 0 else { return false }
        contentAnalysisTask?.cancel()
        frameCommandEpoch &+= 1
        let epoch = frameCommandEpoch
        let foregroundPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        WindowIndex.shared.refreshAsync { [weak self] _ in
            guard let self, self.frameCommandEpoch == epoch, self.accessibilityTrusted,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == foregroundPID else { return }
            self.inventoryCommandDepth += 1
            defer { self.inventoryCommandDepth -= 1 }
            action()
        }
        return true
    }

    /// Event-driven model refresh: never touches the status message so it does
    /// not clobber the feedback of the command that just ran.
    private func syncModel() {
        guard accessibilityTrusted else { return }
        WindowIndex.shared.refreshChangedAsync { [weak self] discovered in
            self?.rebuildModel(from: discovered, announce: false)
        }
    }

    /// Updates one moved/resized window from its AX notification. A geometry
    /// event must not trigger a full discovery across every running app.
    private func syncWindowGeometry(element: AXUIElement, frame: CGRect) {
        guard let index = windows.indices.first(where: { index in
            guard let tracked = elements[windows[index].id] else { return false }
            return CFEqual(tracked, element)
        }) else { return }
        // A command in flight owns this window's geometry. An event that is not
        // the frame the command asked for is an animation step or the app's own
        // answer; the verification readback is the authority, so the model must
        // not oscillate on it.
        let key = frameIdentity(for: windows[index])
        if let key, let pending = pendingFrameTargets[key],
           FrameMismatch.isAtTarget(frame, target: pending) == false {
            return
        }
        windows[index].x = frame.minX
        windows[index].y = frame.minY
        windows[index].width = frame.width
        windows[index].height = frame.height
        noteLayoutDrift(key: key, frame: frame)
    }

    func refreshRealWindows() {
        accessibilityTrusted = AXIsProcessTrusted()
        guard accessibilityTrusted else {
            status = "Accessibility not granted · open Settings"
            return
        }
        screenRecordingTrusted = WindowCapture.isAuthorized
        WindowIndex.shared.refreshAsync { [weak self] discovered in
            guard let self, self.accessibilityTrusted else { return }
            self.rebuildModel(from: discovered, announce: true)
            self.requestFocusRead(.inventory)
            if !self.didInitialRecall {
                self.didInitialRecall = true
                self.recallOffscreenWindows()
            }
        }
    }

    private func rebuildModel(from inventory: [WindowController.WindowInfo], announce: Bool) {
        let discovered = inventory.filter { !$0.minimized && !$0.temporarilyUnavailable }
        var existingBySystemID: [String: WorkspaceWindow] = [:]
        for window in windows {
            if let systemID = window.systemID { existingBySystemID[systemID] = window }
        }
        var updated: [WorkspaceWindow] = []
        var newElements: [UUID: AXUIElement] = [:]

        for info in discovered {
            let existing = existingBySystemID.removeValue(forKey: info.id)
            let window = WorkspaceWindow(
                id: existing?.id ?? UUID(),
                title: info.title,
                appName: info.appName,
                x: info.frame.origin.x,
                y: info.frame.origin.y,
                width: info.frame.width,
                height: info.frame.height,
                tint: existing?.tint ?? tint(for: info.appName),
                systemID: info.id
            )
            updated.append(window)
            newElements[window.id] = info.element
        }

        windows = updated
        elements = newElements
        selectedID = updated.contains(where: { $0.id == selectedID }) ? selectedID : updated.first?.id
        guard announce else { return }
        status = shortcutsBlocked > 0
            ? "Ready · \(shortcutsBlocked) shortcuts taken by another app"
            : "Ready · \(updated.count) windows"
    }

    /// Published windows, including minimised ones. Inventory-consuming
    /// commands request a fresh asynchronous snapshot before entering here.
    func actionableWindows() -> [ActionableWindow] {
        WindowIndex.shared.snapshot(includeMinimized: true).map { info in
            ActionableWindow(id: info.id, title: info.title, appName: info.appName,
                             frame: info.frame, pid: info.pid, minimized: info.minimized,
                             element: info.element, color: color(for: info.appName),
                             windowID: info.windowID, icon: icon(for: info.pid),
                             state: state(for: info), fullScreen: info.fullScreen)
        }
    }

    /// Maps the most recently published index snapshot without causing a fresh
    /// system-wide Accessibility scan.
    func cachedActionableWindows() -> [ActionableWindow] { actionableWindows() }

    private func validatedSelection(_ requested: [ActionableWindow]) -> [ActionableWindow] {
        let live = Dictionary(actionableWindows().map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
        return requested.compactMap { live[$0.id] }.filter { $0.state != .unavailable }
    }

    /// Stable switcher order: windows visited most recently first, followed by
    /// never-focused windows in alphabetical order. CG stacking order is
    /// intentionally ignored because it can vary between discovery scans.
    func orderedWindowsForPalette(_ candidates: [ActionableWindow]) -> [ActionableWindow] {
        let recency = Dictionary(uniqueKeysWithValues:
            recentFocusedWindowIDs.enumerated().map { ($0.element, $0.offset) })
        return candidates.sorted { lhs, rhs in
            let leftRank = recency[lhs.id]
            let rightRank = recency[rhs.id]
            if let leftRank, let rightRank, leftRank != rightRank { return leftRank < rightRank }
            if leftRank != nil && rightRank == nil { return true }
            if leftRank == nil && rightRank != nil { return false }
            let appOrder = lhs.appName.localizedStandardCompare(rhs.appName)
            if appOrder != .orderedSame { return appOrder == .orderedAscending }
            let titleOrder = lhs.title.localizedStandardCompare(rhs.title)
            if titleOrder != .orderedSame { return titleOrder == .orderedAscending }
            return lhs.id < rhs.id
        }
    }

    private func recordFrontmostWindowFocus(_ frontmost: WindowController.Frontmost) {
        guard case let .window(focused) = frontmost else { return }
        ActiveDisplayTracker.shared.noteFocus(frame: focused.frame)
        let snapshot = WindowIndex.shared.snapshot(includeMinimized: true)
        let known = snapshot.first(where: { CFEqual($0.element, focused.element) })
            ?? snapshot.first(where: {
                $0.pid == focused.pid && $0.title == focused.title && $0.frame == focused.frame
            })
        let id = known?.id ?? focused.id
        recentFocusedWindowIDs.removeAll { $0 == id }
        recentFocusedWindowIDs.insert(id, at: 0)
        if recentFocusedWindowIDs.count > 64 {
            recentFocusedWindowIDs.removeLast(recentFocusedWindowIDs.count - 64)
        }
    }

    /// The windows a layout command may arrange: the ones actually on screen —
    /// not minimised, not full screen, and not owned by an app that is hidden. A
    /// window nobody can see must not be pulled out of the Dock or out from
    /// under a scene keeping it away, and it must not take a tile from a window
    /// that is visible; a full-screen window has no frame of ours to set, and
    /// counting it would leave the grid one cell short (T18/T24).
    ///
    /// The index is re-read first: the command must see the windows that are
    /// there now (T24).
    private func arrangeableSet() -> ArrangeableSet {
        Self.arrangeableSet(from: actionableWindows()) {
            NSRunningApplication(processIdentifier: $0)?.isHidden ?? false
        }
    }

    /// The windows a layout command arranges (T18).
    private func arrangeableWindows() -> [ActionableWindow] { arrangeableSet().windows }

    /// The live screens a layout command may place windows on, in
    /// `NSScreen.screens` order, with their usable areas in AX coordinates.
    private func layoutScreens() -> [LayoutScreen] {
        var seen = Set<CGDirectDisplayID>()
        return NSScreen.screens.compactMap { screen in
            guard let id = Self.displayID(of: screen), seen.insert(id).inserted else { return nil }
            return LayoutScreen(id: id, area: WindowController.axVisibleFrame(for: screen))
        }
    }

    /// The windows of a layout command, split by the display each one is on.
    /// Every preset is applied per screen, in that screen's own area: a tile
    /// never moves a window across displays just because another one is the
    /// focused display (`NSScreen.main`).
    private func layoutGroups(for windows: [ActionableWindow]) -> [LayoutGroup] {
        Self.layoutGroups(for: windows, screens: layoutScreens()) { window in
            self.layoutDisplayID(for: window)
        }
    }

    /// The size floors of a command's windows, in the same order. A window the
    /// memory knows nothing about contributes no constraint.
    private func layoutMinimums(for windows: [ActionableWindow]) -> [CGSize] {
        windows.map { window in
            sizeLimits.limits(for: window.id, bundleId: bundleID(for: window.pid)).minimum
        }
    }

    /// What the size memory knows about a frame command's target.
    private func limits(for target: WindowController.WindowInfo) -> WindowSizeLimits {
        guard let identity = sizeLimitIdentity(for: target) else { return WindowSizeLimits() }
        return sizeLimits.limits(for: identity, bundleId: bundleID(for: target.pid))
    }

    /// The display holding most of a window, by usable area. `nil` when no
    /// display holds it at all (an off-screen window), so the pure partition
    /// can apply its own deterministic fallback instead of silently borrowing
    /// the focused display.
    private func layoutDisplayID(for window: ActionableWindow) -> CGDirectDisplayID? {
        var bestID: CGDirectDisplayID?
        var bestArea: CGFloat = 0
        for screen in NSScreen.screens {
            let hit = WindowController.axVisibleFrame(for: screen).intersection(window.frame)
            let area = hit.isNull ? 0 : hit.width * hit.height
            guard area >= 1, let id = Self.displayID(of: screen) else { continue }
            if area > bestArea + 0.5 {
                bestArea = area
                bestID = id
            }
        }
        return bestID
    }

    /// The stable identity of a screen, the only one that survives a reconnect
    /// or a change of origin. `NSScreenNumber` is a `CGDirectDisplayID`.
    nonisolated static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?
            .uint32Value
    }

    /// The app icon, looked up once per pid and cached (T3).
    private func icon(for pid: pid_t) -> NSImage? {
        if let cached = iconCache[pid] { return cached }
        let icon = NSRunningApplication(processIdentifier: pid)?.icon
        if let icon { iconCache[pid] = icon }
        return icon
    }

    /// Whether a window is on screen or minimised (T5).
    private func state(for info: WindowController.WindowInfo) -> WindowState {
        info.temporarilyUnavailable ? .unavailable : (info.minimized ? .minimized : .normal)
    }

    func windowInfo(for window: ActionableWindow) -> WindowController.WindowInfo {
        WindowController.WindowInfo(
            id: window.id, title: window.title, appName: window.appName,
            element: window.element, frame: window.frame, pid: window.pid,
            windowID: window.windowID, minimized: window.minimized
        )
    }

    /// Brings a window back on screen and focuses it: un-minimises it and, if it
    /// is off-screen, clamps its current size inside the visible area.
    func bringOnScreen(_ window: ActionableWindow) {
        guard window.state != .unavailable else {
            NSRunningApplication(processIdentifier: window.pid)?.activate()
            status = "\(window.appName) · window temporarily unavailable"
            return
        }
        let screen = WindowController.screen(forAXFrame: window.frame)
        let area = WindowController.axVisibleFrame(for: screen)
        // Already on screen and not minimised: just focus it.
        if !window.minimized, let frame = WindowController.frame(of: window.element), area.contains(frame) {
            focus(window)
            return
        }
        if window.minimized {
            try? WindowController.setMinimized(false, for: window.element)
        }
        let raw = WindowController.frame(of: window.element)?.size ?? window.frame.size
        let width = raw.width > 120 ? min(raw.width, area.width) : area.width * 0.6
        let height = raw.height > 120 ? min(raw.height, area.height) : area.height * 0.6
        let x = min(max(window.frame.minX, area.minX), area.maxX - width)
        let y = min(max(window.frame.minY, area.minY), area.maxY - height)
        let target = CGRect(x: x, y: y, width: width, height: height)
        applyFrame(target, to: windowInfo(for: window), reason: "brought on screen")
        activate(window)
    }

    func focus(_ window: ActionableWindow) {
        if window.minimized { try? WindowController.setMinimized(false, for: window.element) }
        activate(window)
        status = "\(window.appName) · focused"
    }

    // MARK: - Window groups (G0/G2)

    /// Reads the saved groups once, at start, so they survive a restart. A
    /// missing or unreadable file simply means no groups (see `GroupStore`).
    private func loadGroups() {
        var loaded: [Int: WindowGroup] = [:]
        for group in groupStore.load() where (1...9).contains(group.slot) {
            loaded[group.slot] = group
        }
        groups = loaded
    }

    // MARK: - Utility bar buttons (F1)

    /// Reads the buttons file at start and after a hand edit. A missing file
    /// migrates the old comma-separated hidden list once and then drops it, so
    /// deleting the file cannot bring back a choice the user has since changed.
    private func loadBarConfiguration() {
        let snapshot = barConfigurationStore.load()
        switch snapshot.state {
        case .missing:
            guard let legacy = Settings.string(.utilityBarHiddenItems),
                  let migrated = BarConfiguration.migrated(fromLegacyHidden: legacy) else {
                barConfiguration = .defaults
                barConfigurationState = .missing
                barConfigurationModified = nil
                return
            }
            barConfiguration = migrated
            if barConfigurationStore.save(migrated) {
                Settings.remove(.utilityBarHiddenItems)
                barConfigurationState = .loaded
                barConfigurationModified = barConfigurationStore.modificationDate()
            } else {
                barConfigurationState = .missing
            }
        case .loaded, .corrupt, .futureVersion:
            barConfiguration = snapshot.configuration
            barConfigurationState = snapshot.state
            barConfigurationModified = barConfigurationStore.modificationDate()
        }
    }

    /// Stores `group` and writes the whole set to disk. Every group mutation goes
    /// through here, so the file can never drift from the in-memory state.
    private func commit(_ group: WindowGroup) {
        groups[group.slot] = group
        groupStore.save(groups.values.sorted { $0.slot < $1.slot })
    }

    /// A live window reduced to the fields a group remembers.
    func identity(for window: ActionableWindow) -> WindowIdentity {
        WindowIdentity(id: window.id,
                       bundleId: NSRunningApplication(processIdentifier: window.pid)?.bundleIdentifier,
                       appName: window.appName,
                       title: window.title,
                       document: WindowController.document(of: window.element))
    }

    private func identity(for info: WindowController.WindowInfo) -> WindowIdentity {
        WindowIdentity(id: info.id,
                       bundleId: NSRunningApplication(processIdentifier: info.pid)?.bundleIdentifier,
                       appName: info.appName,
                       title: info.title,
                       document: WindowController.document(of: info.element))
    }

    /// Adds the frontmost window to group `slot`, or removes it when already
    /// there. Adding to the group that is currently on screen re-presents it, so
    /// the newcomer is brought forward with it (T15).
    func toggleGroupMembership(slot: Int) {
        guard (1...9).contains(slot) else { return }
        guard accessibilityTrusted else {
            HUDController.shared.show(HUDMessage.accessibilityNotGranted)
            return
        }
        guard let front = WindowController.frontmostWindow() else {
            HUDController.shared.show(HUDMessage.noWindow)
            return
        }
        toggleMembership(ref: WindowRef(identity: identity(for: front)), in: slot)
    }

    /// Adds or removes one specific window to/from group `slot`, persisting the
    /// change and reporting it. Used by the palette, where the window comes from
    /// a card rather than from the frontmost app. Adding to the group that is
    /// currently on screen re-presents it. Returns `true` when it was added.
    @discardableResult
    func toggleMembership(of window: ActionableWindow, in slot: Int) -> Bool {
        toggleMembership(ref: WindowRef(identity: identity(for: window)), in: slot)
    }

    /// The one place membership mutates: commit to memory and disk, report, and
    /// re-present the group along the way when it is the one on screen.
    @discardableResult
    private func toggleMembership(ref: WindowRef, in slot: Int) -> Bool {
        guard (1...9).contains(slot) else { return false }
        var group = groups[slot] ?? WindowGroup(slot: slot)

        if let index = group.members.firstIndex(where: { $0.matches(ref) }) {
            group.members.remove(at: index)
            commit(group)
            showGroupNotice("Removed from \(group.displayName) · \(count(group.members.count))",
                            symbol: "minus.circle.fill")
            return false
        }
        group.members.append(ref)
        commit(group)
        showGroupNotice("Added to \(group.displayName) · \(count(group.members.count))",
                        symbol: "plus.circle.fill")
        if activeGroupSlot == slot { recallGroup(slot: slot, announce: false) }
        return true
    }

    /// The notice rule for groups (T55): one gate, so the seven call sites do not
    /// each grow an `if`. Informative changes can be silenced; an answer to
    /// something the user asked for is always shown.
    var groupNoticePolicy: GroupNoticePolicy {
        GroupNoticePolicy(announcesChanges: announceGroupChanges)
    }

    private func showGroupNotice(_ text: String, symbol: String,
                                 scope: GroupNoticeScope = .change) {
        guard groupNoticePolicy.shows(scope) else { return }
        HUDController.shared.show(text, symbol: symbol)
    }

    /// The windows of `group` that are live in `windows`, in the group's saved
    /// order. Uses the same ladder as a recall, so ticks match what a recall
    /// would actually lay out.
    func groupMembers(of slot: Int, among windows: [ActionableWindow]) -> [ActionableWindow] {
        guard let group = groups[slot], !group.members.isEmpty else { return [] }
        let matches = GroupMatcher.match(group.members, to: windows.map { identity(for: $0) })
        return matches.compactMap { $0.map { windows[$0] } }
    }

    /// Whether `window` belongs to group `slot` right now.
    func groupContains(_ slot: Int, window: ActionableWindow) -> Bool {
        guard let group = groups[slot] else { return false }
        let ref = WindowRef(identity: identity(for: window))
        return group.members.contains { $0.matches(ref) }
    }

    /// Which groups each live window belongs to, keyed by window id — what the
    /// palette badges on the thumbnails. Each group is matched on its own (a
    /// window can sit in several), with the same ladder as a recall.
    func groupSlots(among windows: [ActionableWindow]) -> [String: [Int]] {
        let used = groups.filter { !$0.value.members.isEmpty }
        guard !used.isEmpty else { return [:] }
        let identities = windows.map { identity(for: $0) }
        var result: [String: [Int]] = [:]
        for slot in used.keys.sorted() {
            let matches = GroupMatcher.match(groups[slot]!.members, to: identities)
            for index in Set(matches.compactMap { $0 }) {
                result[windows[index].id, default: []].append(slot)
            }
        }
        return result
    }

    // MARK: - Remembering where a group's windows are (T15)

    /// Remembers `frame` as the place `target` has now, in every group that owns
    /// it. A move arrives through `applyFrame` as a raw window; it is matched
    /// back to the model here, so the group is found by the same identity a
    /// recall would use.
    private func rememberArrangement(_ frame: CGRect, for target: WindowController.WindowInfo) {
        guard let index = matchingIndex(for: target) else { return }
        rememberArrangement(frame, ofModelWindowAt: index)
    }

    /// Remembers `frame` for the model window at `index`, in every group that
    /// owns it.
    private func rememberArrangement(_ frame: CGRect, ofModelWindowAt index: Int) {
        guard let ref = ref(forModelWindowAt: index) else { return }
        rememberArrangement(frame, ref: ref)
    }

    /// Remembers `frame` for a live member window, matched by the identity a
    /// recall uses.
    private func rememberArrangement(_ frame: CGRect, of window: ActionableWindow) {
        rememberArrangement(frame, ref: WindowRef(identity: identity(for: window)))
    }

    /// The one place a frame is written to a group: every group holding this
    /// window gets it, keyed by the *member's* own saved id — the key a recall
    /// looks up, which survives a restart where a fresh system id would not.
    /// In memory only; the file follows on a short debounce.
    private func rememberArrangement(_ frame: CGRect, ref: WindowRef) {
        // A display transition moves windows as a rescue, not as the arrangement
        // the user chose. Writing those frames back would erase the layout the
        // snapshot exists to bring back.
        guard displayTransitionActive == false else { return }
        var changed = false
        for slot in groups.keys {
            guard var group = groups[slot],
                  let index = group.members.firstIndex(where: { $0.matches(ref) }) else { continue }
            let key = group.members[index].id
            guard group.frames[key] != frame else { continue }
            group.frames[key] = frame
            groups[slot] = group
            changed = true
        }
        guard changed else { return }
        arrangementDirty = true
        scheduleArrangementFlush()
    }

    /// The saved-reference form of a model window: the same fields a group
    /// stores, read back so a frame can be remembered under a key that survives
    /// a restart.
    private func ref(forModelWindowAt index: Int) -> WindowRef? {
        guard index < windows.count else { return nil }
        let window = windows[index]
        guard let systemID = window.systemID, !systemID.isEmpty else { return nil }
        let element = elements[window.id]
        var pid: pid_t = 0
        if let element { AXUIElementGetPid(element, &pid) }
        return WindowRef(identity: WindowIdentity(
            id: systemID,
            bundleId: pid != 0 ? NSRunningApplication(processIdentifier: pid)?.bundleIdentifier : nil,
            appName: window.appName,
            title: window.title,
            document: element.flatMap { WindowController.document(of: $0) }
        ))
    }

    /// Writes the remembered arrangement once the movement has stopped.
    private func scheduleArrangementFlush() {
        arrangementFlushTimer?.invalidate()
        arrangementFlushTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { [weak self] _ in
            // The timer runs on the main run loop, where the store is isolated.
            MainActor.assumeIsolated { self?.flushArrangement() }
        }
    }

    /// Writes the groups file now if the arrangement changed since the last
    /// write. Called by the debounce timer and again when the app terminates.
    func flushArrangement() {
        arrangementFlushTimer?.invalidate()
        arrangementFlushTimer = nil
        // Never persist a half-reconciled desk; the settle writes the restored
        // arrangement once the transition is over.
        guard displayTransitionActive == false else { return }
        guard arrangementDirty else { return }
        if groupStore.save(groups.values.sorted { $0.slot < $1.slot }) {
            arrangementDirty = false
        } else {
            scheduleArrangementRetry()
        }
    }

    private func scheduleArrangementRetry() {
        arrangementFlushTimer?.invalidate()
        arrangementFlushTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.flushArrangement() }
        }
    }

    // MARK: - Recalling a group: a scene, not a re-disposition (T15)

    /// Brings the members of group `slot` on screen **where they were**: the
    /// arrangement recorded when they were last placed is restored — positions
    /// and sizes as they were, no layout computed, nothing ordered by content.
    /// Windows that are not in the group are put away, so the group is the only
    /// thing on screen.
    ///
    /// A group with nothing recorded yet (saved before T15, or never placed)
    /// brings its windows back where they stand and records that: a group has no
    /// layout of its own (T18) — the arrangement is the user's.
    func recallGroup(slot: Int, announce: Bool = true) {
        if deferUntilFreshInventory({ [weak self] in guard let self else { return }; self.recallGroup(slot: slot, announce: announce) }) { return }
        guard (1...9).contains(slot) else { return }
        guard let group = groups[slot], !group.members.isEmpty else {
            if announce {
                showGroupNotice("\(groupName(slot)) is empty", symbol: "tray", scope: .outcome)
            }
            return
        }

        let (resolved, missing) = resolveGroup(group)
        guard !resolved.isEmpty else {
            showGroupNotice("\(group.displayName) — no windows found",
                            symbol: "exclamationmark.triangle.fill", scope: .outcome)
            return
        }

        // One step back (T17) before anything moves: the scene on screen now, and
        // where the windows about to come into use are standing.
        rememberStepBack(moving: resolved.map(\.window))

        // Entering another scene takes the previous one apart first, so its
        // windows come back and only then does the new group clear the screen.
        if scene?.source != .group(slot) { leaveScene() }

        present(source: .group(slot), title: group.displayName,
                resolved: resolved, arrangement: group.frames,
                missing: missing, announce: announce)
    }

    /// The live members of `group`, in the group's saved order, each with the
    /// reference it matched (the key its remembered frame is stored under).
    ///
    /// The window list is re-read here, not taken from the cache: a member whose
    /// window was opened a moment ago must be recognised, not reported missing
    /// (T22).
    private func resolveGroup(_ group: WindowGroup) -> (resolved: [(ref: WindowRef, window: ActionableWindow)], missing: Int) {
        let live = actionableWindows()
        let matches = GroupMatcher.match(group.members, to: live.map { identity(for: $0) })
        var resolved: [(ref: WindowRef, window: ActionableWindow)] = []
        var missing = 0
        for (index, ref) in group.members.enumerated() {
            if let match = matches[index] {
                if live[match].state == .unavailable { missing += 1 }
                else { resolved.append((ref, live[match])) }
            } else {
                missing += 1
            }
        }
        return (resolved, missing)
    }

    /// Puts one set of windows on screen in use (T15/T17): brings them back,
    /// places them, puts everything else away on their display, and records the
    /// scene — the thing leaving, or undoing, works from.
    ///
    /// `arrangement` is where each window goes, keyed by its ref — the frames a
    /// group remembers, or the frames a caller has just computed for an ad-hoc
    /// scene (the grid `focus(on:)` uses). A window with nothing in the table
    /// keeps the place it is in now: moving it somewhere arbitrary would be
    /// worse than leaving it.
    private func present(source: Scene.Source, title: String,
                         resolved: [(ref: WindowRef, window: ActionableWindow)],
                         arrangement: [String: CGRect],
                         missing: Int, announce: Bool) {
        let members = resolved.map(\.window)
        let area = sceneArea(for: members)

        let planned: [(window: ActionableWindow, frame: CGRect?)] =
            resolved.map { ($0.window, arrangement[$0.ref.id]) }

        // Work from the windows' live state, not the cached index: a window that
        // is really minimised ignores geometry until it is restored, and an app
        // that is hidden draws none of its windows, so its tile stays empty.
        // Both are the reveal half of the spec (§6.2), and it precedes the
        // arranging: a frame set on a window still in the Dock does not stick.
        let reveal = WindowScene.revealPlan(members: members.map { member in
            WindowScene.Candidate(
                id: member.id, pid: member.pid,
                minimized: WindowController.isMinimized(member.element),
                appHidden: NSRunningApplication(processIdentifier: member.pid)?.isHidden ?? false
            )
        })
        for pid in reveal.revealedApps { NSRunningApplication(processIdentifier: pid)?.unhide() }
        var needsRestore: [String: Bool] = [:]
        for id in reveal.restoredWindows {
            guard let member = members.first(where: { $0.id == id }) else { continue }
            try? WindowController.setMinimized(false, for: member.element)
            needsRestore[id] = true
        }
        // `offDesktop` counts members that are not on this Space at all (their
        // CG window number is unknown because they are not in the on-screen
        // list): those get a tile, but no public API can pull them across.
        let offDesktop = members.filter { member in
            !reveal.revealedApps.contains(member.pid)
                && !reveal.restoredWindows.contains(member.id)
                && member.windowID == nil
        }.count

        var applied: [(window: ActionableWindow, frame: CGRect)] = []
        for entry in planned {
            guard let frame = entry.frame else { continue }
            applyFrame(frame, to: windowInfo(for: entry.window), reason: title)
            applied.append((entry.window, frame))
        }

        // Every member ends up with a remembered place, including one that had
        // none: its current frame is written down, so the next recall knows
        // where to put it back. The same frames are the scene's, so putting the
        // scene back after an undo re-places exactly these windows.
        var placed: [String: CGRect] = [:]
        for entry in planned {
            guard let frame = entry.frame ?? WindowController.frame(of: entry.window.element),
                  !WindowController.isMinimized(entry.window.element) else { continue }
            placed[entry.window.id] = frame
            rememberArrangement(frame, of: entry.window)
        }

        // The scene: everything that is not a member goes away, on this display.
        // Done before the members are raised, so the app that had the focus goes
        // away first and the group ends up in front, not something that hid late.
        let removals = putAwayNonMembers(members: members, on: area)
        // Re-presenting the same scene adds nothing (its non-members are already
        // away); the record keeps what an earlier pass put away, so leaving it
        // still brings everything back.
        let previous = scene?.source == source ? scene : nil
        let hiddenApps = (previous?.hiddenApps ?? [])
            + removals.hiddenApps.filter { !(previous?.hiddenApps ?? []).contains($0) }
        let minimized = (previous?.minimizedWindows ?? []) + removals.minimizedWindows
        let putAway = hiddenApps.count + minimized.count
        scene = Scene(source: source, title: title,
                      members: members.map(\.id), frames: placed,
                      hiddenApps: hiddenApps, minimizedWindows: minimized)
        sceneTitle = title

        switch source {
        case let .group(slot): activeGroupSlot = slot
        case .adHoc: activeGroupSlot = nil
        }
        // A deliberate recall brings the whole set forward: tiling only *moves*
        // windows, so without this the windows would stay behind whatever you
        // were using, and one full-screen-sized window there hides every tile
        // that is not its own app's. Each window's app is activated in turn
        // (newest last, so the first window's app ends on top) — only for the
        // windows that are already on this desktop, because activating an app
        // whose window is on another Space would yank you there. Raising then
        // fixes the order inside each app, where a sibling window would
        // otherwise cover a tile.
        // Re-disposing after adding a window must not do any of this: it must
        // not steal focus.
        let focus = members.first
        if announce {
            var activated = Set<pid_t>()
            for window in members.reversed()
            where window.windowID != nil && activated.insert(window.pid).inserted {
                NSRunningApplication(processIdentifier: window.pid)?.activate()
            }
            if let focus { activate(focus) }
        }
        raiseToFront(members, topmost: focus, focusFirst: announce)

        // The app can put its own frame back while the un-minimise animation runs,
        // undoing the placement; re-apply once it has settled.
        let restoring = applied.compactMap { entry -> (WindowController.WindowInfo, CGRect)? in
            guard needsRestore[entry.window.id] == true else { return nil }
            return (windowInfo(for: entry.window), entry.frame)
        }
        if !restoring.isEmpty {
            let restoreEpoch = frameCommandEpoch
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self, self.frameCommandEpoch == restoreEpoch else { return }
                for (target, frame) in restoring {
                    self.applyFrame(frame, to: target, reason: title, animate: false)
                }
            }
        }

        if announce {
            // A focus set is assembled on the spot, so its arrival is the answer
            // to the command; a recalled group is a change the user can silence
            // (T55). The "still away" warning below is never silenced.
            let scope: GroupNoticeScope = source == .adHoc ? .outcome : .change
            let verb = source == .adHoc ? "arranged" : "restored"
            var text = applied.count == 0
                ? "\(title) — \(count(members.count)) in use, where they stand"
                : "\(title) — \(count(applied.count)) \(verb)"
            if applied.count > 0, applied.count < members.count {
                text += " · \(members.count - applied.count) left where they stand"
            }
            if missing > 0 { text += " · \(missing) not found" }
            if offDesktop == 1 { text += " · 1 on another desktop" }
            if offDesktop > 1 { text += " · \(offDesktop) on other desktops" }
            if putAway > 0 { text += " · \(putAway) put away" }
            if groupNoticePolicy.shows(scope) {
                HUDController.shared.show(text, symbol: source == .adHoc
                                          ? "square.grid.3x3.fill" : "arrow.uturn.backward.circle.fill")
            }

            // A member that does not actually come back is never absent in
            // silence: the reveal settles (or does not) within half a second, and
            // what is still in the Dock is counted (T22).
            let feedbackEpoch = frameCommandEpoch
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self, self.frameCommandEpoch == feedbackEpoch else { return }
                let away = members.filter { member in
                    WindowController.isMinimized(member.element)
                        || (NSRunningApplication(processIdentifier: member.pid)?.isHidden ?? false)
                }.count
                guard away > 0 else { return }
                HUDController.shared.show(
                    "\(title) · \(away) \(away == 1 ? "window" : "windows") still away",
                    symbol: "exclamationmark.triangle.fill")
            }
        }
    }

    /// The visible area of the display the group lives on: the one holding most
    /// of its windows (ties to the earliest screen). Scenes are per display
    /// (T15), so a layout computed here never drags a group onto another screen.
    private func sceneArea(for windows: [ActionableWindow]) -> CGRect {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return WindowController.axVisibleFrame(for: nil) }
        var best: NSScreen?
        var bestCount = 0
        for screen in screens {
            let count = windows.filter { WindowController.screen(forAXFrame: $0.frame) === screen }.count
            if count > bestCount { bestCount = count; best = screen }
        }
        return WindowController.axVisibleFrame(for: best ?? NSScreen.main ?? screens[0])
    }

    /// Puts every window that is not in use away on their display (T15/T17) and
    /// reports what was moved, so the caller can record the scene. An app owning
    /// a member stays visible — hiding it would hide the member — and only its
    /// other windows are minimised. Windows the user had already minimised, apps
    /// already hidden, windows we may not touch, and windows on other displays
    /// are left untouched.
    private func putAwayNonMembers(members: [ActionableWindow], on area: CGRect)
        -> (hiddenApps: [pid_t], minimizedWindows: [AXUIElement]) {
        let memberIDs = Set(members.map(\.id))
        // Every live window is offered to the planner, members included: an app
        // owning a member has to be recognised as such, or hiding it would take
        // the member off the screen with it.
        var candidates: [WindowScene.Candidate] = []
        var elements: [String: AXUIElement] = [:]
        // Reality, not the cache: a window opened in the last moment is still a
        // window to put away (T22).
        for window in actionableWindows() {
            guard window.state != .unavailable else { continue }
            let app = NSRunningApplication(processIdentifier: window.pid)
            candidates.append(WindowScene.Candidate(
                id: window.id, pid: window.pid,
                minimized: window.minimized || WindowController.isMinimized(window.element),
                appHidden: app?.isHidden ?? false,
                appHideable: app != nil,
                onDisplay: memberIDs.contains(window.id) || area.intersects(window.frame),
                unmanaged: WindowController.isFullScreen(window.element)
            ))
            elements[window.id] = window.element
        }

        let plan = WindowScene.plan(windows: candidates, members: memberIDs)
        guard !plan.isEmpty else { return ([], []) }

        var hiddenApps: [pid_t] = []
        var minimizedWindows: [AXUIElement] = []
        func minimize(_ element: AXUIElement) {
            if (try? WindowController.setMinimized(true, for: element)) != nil {
                minimizedWindows.append(element)
            }
        }
        for pid in plan.hiddenApps {
            if NSRunningApplication(processIdentifier: pid)?.hide() == true {
                hiddenApps.append(pid)
            } else {
                // The app could not be hidden after all: minimise its windows so
                // the scene is still the only thing on screen.
                for window in candidates where window.pid == pid {
                    if let element = elements[window.id] { minimize(element) }
                }
            }
        }
        for id in plan.minimizedWindows {
            if let element = elements[id] { minimize(element) }
        }
        return (hiddenApps, minimizedWindows)
    }

    /// Takes the scene on screen apart: the apps it hid are shown again and the
    /// windows it minimised are restored — only those, so a window the user has
    /// since opened or minimised himself is his own call. Nothing is left in use
    /// (T15/T17), which is why every other scene command starts here.
    private func leaveScene() {
        guard let current = scene else { return }
        scene = nil
        activeGroupSlot = nil
        sceneTitle = nil
        for pid in current.hiddenApps { NSRunningApplication(processIdentifier: pid)?.unhide() }
        for element in current.minimizedWindows where WindowController.isMinimized(element) {
            try? WindowController.setMinimized(false, for: element)
        }
    }

    /// Leaves the group on screen: the windows it put away come back, and no
    /// group is on screen any more (T15). This is what the *Leave group* menu
    /// item does; entering another group does the same thing first.
    func leaveGroup(announce: Bool = true) {
        guard let slot = activeGroupSlot else { return }
        rememberStepBack()
        leaveScene()
        if announce { showGroupNotice("Left \(groupName(slot))", symbol: "arrow.uturn.backward") }
    }

    // MARK: - Focus: a scene without a group (T17)

    /// Brings a set of windows into use on the spot — the ones ticked in the
    /// switcher, or whatever the caller has in hand — placed in a grid and
    /// nothing saved anywhere. It is the one scene that arranges on entry: there
    /// is no arrangement to restore for a set assembled just now. Entering a
    /// scene again takes the current one apart first, and the step is undoable
    /// like any other.
    func focus(on requested: [ActionableWindow], announce: Bool = true) {
        if deferUntilFreshInventory({ [weak self] in guard let self else { return }; self.focus(on: requested, announce: announce) }) { return }
        let windows = validatedSelection(requested)
        guard !windows.isEmpty else { return }
        let area = sceneArea(for: windows)
        let geometry = TilingEngine.layout(.grid, count: windows.count, in: area, gap: gap,
                                           minimums: layoutMinimums(for: windows))
        var resolved: [(ref: WindowRef, window: ActionableWindow)] = []
        var arrangement: [String: CGRect] = [:]
        for (index, window) in windows.enumerated() {
            let ref = WindowRef(identity: identity(for: window))
            resolved.append((ref, window))
            if index < geometry.frames.count,
               TilingEngine.LayoutGeometry.isPlaced(geometry.frames[index]) {
                arrangement[ref.id] = geometry.frames[index]
            }
        }
        rememberStepBack(moving: windows)
        if scene?.source != .adHoc { leaveScene() }
        present(source: .adHoc, title: "Focus",
                resolved: resolved, arrangement: arrangement,
                missing: 0, announce: announce)
    }

    /// Sends the frontmost window to the tray: it leaves the scene while the
    /// rest stay in use (T17). It is put away by the same rules as any other
    /// window out of use — minimised, or its whole app when that was the app's
    /// last window in use.
    func putAwayFrontWindow() {
        if deferUntilFreshInventory({ [weak self] in guard let self else { return }; self.putAwayFrontWindow() }) { return }
        guard let current = scene else {
            HUDController.shared.show(HUDMessage.nothingInUse)
            return
        }
        guard let front = WindowController.frontmostWindow() else {
            HUDController.shared.show(HUDMessage.noWindow)
            return
        }
        // Match by the stable system id first, then by the element itself: the
        // frontmost window's identity is the same one the scene recorded.
        let live = actionableWindows()
        guard let target = live.first(where: { $0.id == front.id || CFEqual($0.element, front.element) }) else {
            HUDController.shared.show(HUDMessage.noWindow)
            return
        }
        guard current.members.contains(target.id) else {
            status = "\(front.appName) is not in use"
            return
        }
        let remaining = current.members.filter { $0 != target.id }
        // First back to how the scene found things, then in with one window
        // fewer, so the one taken out follows the ordinary rules.
        rememberStepBack()
        leaveScene()
        guard !remaining.isEmpty else {
            HUDController.shared.show(HUDMessage.nothingLeftInUse)
            return
        }
        presentLive(ids: remaining, like: current, announce: true)
    }

    /// Puts everything away back on screen, scene and all (T17): the apps the
    /// scene hid show again and its windows come back. The way out of a scene
    /// that went wrong partway through.
    func showEverything(announce: Bool = true) {
        guard scene != nil else {
            if announce { HUDController.shared.show(HUDMessage.nothingPutAway) }
            return
        }
        rememberStepBack()
        leaveScene()
        if announce { HUDController.shared.show(HUDMessage.everythingBack) }
    }

    /// One step back (T17): the apps and windows the last transition put away
    /// come back, the windows it moved return where they stood, and the scene
    /// that was on screen before comes into use again. One level only.
    func undoScene(announce: Bool = true) {
        if deferUntilFreshInventory({ [weak self] in guard let self else { return }; self.undoScene(announce: announce) }) { return }
        guard let undo = sceneUndo else {
            if announce { HUDController.shared.show(HUDMessage.nothingToUndo) }
            return
        }
        sceneUndo = nil
        leaveScene()
        // The windows the transition had moved go back where they stood before.
        let live = actionableWindows()
        for (id, frame) in undo.frames {
            guard let window = live.first(where: { $0.id == id }) else { continue }
            applyFrame(frame, to: windowInfo(for: window), reason: "undo", animate: false)
            rememberArrangement(frame, of: window)
        }
        if let previous = undo.scene { restore(previous, announce: announce) }
        else if announce { HUDController.shared.show(HUDMessage.undone) }
    }

    /// Notes one step back (T17) before a transition moves anything: the scene
    /// as it is now, and where the windows it is about to move are standing.
    private func rememberStepBack(moving moved: [ActionableWindow] = []) {
        var frames: [String: CGRect] = [:]
        for window in moved {
            guard let frame = WindowController.frame(of: window.element),
                  !WindowController.isMinimized(window.element) else { continue }
            frames[window.id] = frame
        }
        sceneUndo = SceneUndo(scene: scene, frames: frames)
    }

    /// Puts the windows of a scene that was on screen back, in its places and
    /// with its layout (T17, and what an undo does).
    private func restore(_ previous: Scene, announce: Bool) {
        presentLive(ids: previous.members, like: previous, announce: announce)
    }

    /// Resolves window ids against the live windows and presents them the way
    /// `like` had them placed. An id whose window is gone is simply skipped: a
    /// scene is not a promise that a window still exists.
    private func presentLive(ids: [String], like previous: Scene, announce: Bool) {
        let live = actionableWindows()
        var resolved: [(ref: WindowRef, window: ActionableWindow)] = []
        var arrangement: [String: CGRect] = [:]
        for id in ids {
            guard let window = live.first(where: { $0.id == id }) else { continue }
            resolved.append((WindowRef(identity: identity(for: window)), window))
            if let frame = previous.frames[window.id] { arrangement[window.id] = frame }
        }
        guard !resolved.isEmpty else {
            if announce {
                HUDController.shared.show(
                    HUDMessage.windowNoLongerThere(title: previous.title))
            }
            return
        }
        present(source: previous.source, title: previous.title,
                resolved: resolved, arrangement: arrangement,
                missing: 0, announce: announce)
    }

    /// Empties a group, keeping its number and name. Its remembered arrangement
    /// goes with the members: a refilled group starts from a clean slate.
    func clearGroup(slot: Int) {
        guard var group = groups[slot] else { return }
        group.members.removeAll()
        group.frames.removeAll()
        commit(group)
        if activeGroupSlot == slot { leaveGroup(announce: false) }
        showGroupNotice("\(group.displayName) cleared", symbol: "trash.fill")
    }

    func groupName(_ slot: Int) -> String {
        groups[slot]?.displayName ?? "Group \(slot)"
    }

    /// Renames a group. A blank name clears the custom one, so the group goes
    /// back to being called "Group N" — there is no way to end up with a name
    /// that is only whitespace.
    func renameGroup(slot: Int, name: String) {
        guard (1...9).contains(slot) else { return }
        var group = groups[slot] ?? WindowGroup(slot: slot)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let newName = trimmed.isEmpty ? nil : trimmed
        guard group.name != newName else { return }
        group.name = newName
        commit(group)
    }

    /// Whether group `slot` has no saved members (missing counts as empty).
    func groupIsEmpty(_ slot: Int) -> Bool {
        groups[slot]?.members.isEmpty ?? true
    }

    /// Menu label for `slot`: the group's name plus its member count when it has
    /// any, so the menu says up front what a recall would lay out.
    func groupMenuLabel(_ slot: Int) -> String {
        let members = groups[slot]?.members.count ?? 0
        let name = groupName(slot)
        return members > 0 ? "\(name) · \(members)" : name
    }

    private func count(_ value: Int) -> String {
        "\(value) window\(value == 1 ? "" : "s")"
    }

    /// Asks the window to close by pressing its close button, so the app keeps
    /// control of any unsaved-changes prompt.
    func close(_ window: ActionableWindow) {
        if WindowController.close(window.element) {
            status = "\(window.appName) · close requested"
        } else {
            status = "⚠︎ \(window.appName) · this window cannot be closed"
        }
    }

    func minimize(_ window: ActionableWindow) {
        do {
            try WindowController.setMinimized(true, for: window.element)
            status = "\(window.appName) · minimized"
        } catch {
            status = "⚠︎ \(window.appName) · \(error.localizedDescription)"
        }
    }

    /// Quits the window's application. `terminate()` is unforced, so the app
    /// still shows its own unsaved-changes prompt. MakiDesk never quits itself.
    func quit(_ window: ActionableWindow) {
        guard window.pid != ProcessInfo.processInfo.processIdentifier else {
            status = "⚠︎ Not quitting MakiDesk itself"
            return
        }
        guard let app = NSRunningApplication(processIdentifier: window.pid) else {
            status = "⚠︎ \(window.appName) · no longer running"
            return
        }
        app.terminate()
        status = "\(window.appName) · quit requested"
    }

    private func activate(_ window: ActionableWindow) {
        NSRunningApplication(processIdentifier: window.pid)?.activate()
        WindowController.raise(window.element)
        WindowController.focus(window.element)
    }

    /// Puts `windows` above the rest. A tiling command only *moves* windows, so
    /// a window of the same app that is not in the set — the app's last used
    /// sibling, most often — would otherwise sit right on top of a tile and the
    /// layout would look half-empty. `topmost` (the first one by default) is
    /// raised last, so it ends up on top; with `focusFirst` the keyboard focus
    /// follows it, which is what a deliberate group recall wants.
    private func raiseToFront(_ windows: [ActionableWindow],
                              topmost: ActionableWindow? = nil,
                              focusFirst: Bool = false) {
        let top = topmost ?? windows.first
        for window in windows.reversed() where window.id != top?.id {
            WindowController.raise(window.element)
        }
        if let top { WindowController.raise(top.element) }
        if focusFirst, let top { WindowController.focus(top.element) }
    }

    // MARK: - Peek (T16)

    /// Whether a window is designated for the peek.
    var peekIsDesignated: Bool { peekRef != nil }

    /// Designates the frontmost window for the peek — or takes the designation
    /// away, when it already is that window. The designated window is **put
    /// away** (its app hidden when nothing else of that app is on screen,
    /// otherwise the window minimised), so the peek is the only way to see it,
    /// and it is brought back when the designation goes. Session only: nothing is
    /// written to disk and quitting forgets which window it was.
    func togglePeekDesignation() {
        if deferUntilFreshInventory({ [weak self] in guard let self else { return }; self.togglePeekDesignation() }) { return }
        guard let target = WindowController.frontmostWindow() else {
            status = "No controllable frontmost window"
            return
        }
        let ref = WindowRef(identity: identity(for: target))
        if let current = peekRef, current.matches(ref) {
            clearPeek()
            return
        }
        // One designated window at a time: the previous one comes back before
        // this one goes away, so a designation is never lost in the Dock.
        if peekRef != nil { clearPeek(announce: false) }
        peekRef = ref
        peekName = target.appName
        peekLastImage = nil            // never show the previous window's image

        guard let live = liveWindow(for: ref) else {
            HUDController.shared.show(HUDMessage.peekReady(app: target.appName, putAway: true))
            return
        }
        let putAway = putAwayForPeek(live)
        HUDController.shared.show(
            HUDMessage.peekReady(app: target.appName, putAway: putAway))
    }

    /// Takes the window out of sight for the peek: the app is hidden when there
    /// is nothing else of it to keep, otherwise the window is minimised.
    /// Returns whether it went away.
    private func putAwayForPeek(_ window: ActionableWindow) -> Bool {
        let siblingsOnScreen = actionableWindows().contains {
            $0.pid == window.pid && $0.id != window.id && !$0.minimized
        }
        if !siblingsOnScreen, let app = NSRunningApplication(processIdentifier: window.pid), app.hide() {
            return true
        }
        return (try? WindowController.setMinimized(true, for: window.element)) != nil
    }

    /// Brings a designated window back on screen, where the peek left it: it is
    /// un-minimised, and its app shown again when the peek hid it. Nothing is
    /// moved and nothing takes the focus — a designation is not a command.
    private func restorePeekWindow(_ ref: WindowRef) {
        guard let window = liveWindow(for: ref) else { return }
        if NSRunningApplication(processIdentifier: window.pid)?.isHidden == true {
            NSRunningApplication(processIdentifier: window.pid)?.unhide()
        }
        if WindowController.isMinimized(window.element) {
            try? WindowController.setMinimized(false, for: window.element)
        }
    }

    /// Takes the designation away, brings the window back and closes the overlay.
    func clearPeek(announce: Bool = true) {
        if let ref = peekRef { restorePeekWindow(ref) }
        peekRef = nil
        peekName = nil
        peekLastImage = nil
        hidePeek()
        if announce {
            HUDController.shared.show(HUDMessage.peekCleared)
        }
    }

    /// Shows the designated window while ⌃⌥H is held. Read-only: nothing is
    /// moved, activated or written, and the overlay takes no focus.
    func showPeek() {
        guard let ref = peekRef else {
            HUDController.shared.show(HUDMessage.peekNotDesignated)
            return
        }
        guard peekHold.press() else { return }        // already showing (key repeat)
        peekCaptureGeneration &+= 1
        let captureGeneration = peekCaptureGeneration
        guard WindowCapture.isAuthorized else {
            peekHold.cancel()
            HUDController.shared.show(HUDMessage.peekNeedsScreenRecording)
            return
        }
        armPeekWatchdog()
        armPeekEscape()

        let found = liveWindow(for: ref)
        if let found, isOnScreen(found) {
            // Nothing to peek at: the window is right there on screen.
            HUDController.shared.show(HUDMessage.peekAlreadyOnScreen(app: found.appName))
            return
        }
        guard let found else {
            // Closed since it was designated: the last image from this session,
            // badged, and the way to drop the designation in the HUD.
            if let image = peekLastImage {
                PeekPanel.shared.show(image: image, appName: peekName ?? ref.appName,
                                      badge: "Non più aperta")
            }
            HUDController.shared.show(HUDMessage.peekNoLongerOpen)
            return
        }
        // The overlay appears at once with the app name; the image replaces the
        // placeholder as the live capture comes back.
        let appName = found.appName
        let pid = found.pid
        let frame = found.frame
        PeekPanel.shared.show(image: nil, appName: appName, badge: nil)
        peekCaptureTask?.cancel()
        peekCaptureTask = Task { @MainActor [weak self] in
            let image = await WindowCapture.captureWindow(pid: pid, near: frame)
            guard let self, self.peekHold.isHolding,
                  self.peekCaptureGeneration == captureGeneration else { return }
            guard let image else {
                PeekPanel.shared.show(image: nil, appName: appName, badge: "Non disponibile")
                return
            }
            self.peekLastImage = image
            PeekPanel.shared.show(image: image, appName: appName, badge: nil)
        }
    }

    /// Closes the overlay and disarms everything that was watching the hold.
    func hidePeek() {
        peekCaptureTask?.cancel()
        peekCaptureTask = nil
        peekCaptureGeneration &+= 1
        peekHold.release()
        peekWatchdog?.invalidate()
        peekWatchdog = nil
        shortcutManager?.unregister(peekEscapeKey)
        peekEscapeKey = nil
        PeekPanel.shared.hide()
    }

    /// The live window behind a ref, if it is still around — minimised, or owned
    /// by a hidden app, which is exactly what the peek is for.
    private func liveWindow(for ref: WindowRef) -> ActionableWindow? {
        let live = actionableWindows()
        let match = GroupMatcher.match([ref], to: live.map { identity(for: $0) })
        guard let index = match.first ?? nil, live.indices.contains(index) else { return nil }
        return live[index]
    }

    /// Whether a window really is visible now: a normal state (not minimised)
    /// and its app not hidden.
    private func isOnScreen(_ window: ActionableWindow) -> Bool {
        guard window.state == .normal else { return false }
        return !(NSRunningApplication(processIdentifier: window.pid)?.isHidden ?? false)
    }

    /// Closes a hold whose release never came — the key let go while another app
    /// held it, a stuck modifier. Without it the overlay would sit there with no
    /// key down, looking like a window that cannot be dismissed.
    private func armPeekWatchdog() {
        peekWatchdog?.invalidate()
        peekWatchdog = Timer.scheduledTimer(withTimeInterval: peekHold.holdWatchdog + 0.5,
                                            repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.peekHold.hasExpired else { return }
                self.status = "Peek closed (the key release was lost)"
                self.hidePeek()
            }
        }
    }

    /// Esc closes the peek early. Registered only while the overlay is up: the
    /// key belongs to whatever else is on screen the rest of the time.
    private func armPeekEscape() {
        guard peekEscapeKey == nil else { return }
        peekEscapeKey = shortcutManager?.registerEscape { [weak self] in self?.hidePeek() }
    }

    // MARK: - Screen changes (B6)

    private func handleScreenChange() {
        hidePeek()
        let fingerprint = DisplayFingerprint(screens: NSScreen.screens)
        // A notification that changed nothing is a spurious fire, not a desk
        // transition: the fingerprint includes the Dock and the menu bar.
        if displayTransitionActive == false,
           fingerprint.signature == lastSettledFingerprint {
            return
        }
        // The first notification of a transition saves the departing layout
        // before anything is rescued. Later notifications in the same
        // transition only restart the settle window.
        if displayTransitionActive == false {
            snapshotLayoutForCurrentDisplays()
            displayTransitionActive = true
            displaySettleAttempts = 0
        }
        scheduleDisplaySettle(after: displaySettleDelay())
    }

    /// A wake may not produce a screen-parameter notification when a display
    /// keeps the same mode. Start the same guarded transition explicitly so
    /// the final inventory is read after macOS has had time to reconnect panels.
    private func handleWake() {
        lastWakeAt = Date()
        let fingerprint = DisplayFingerprint(screens: NSScreen.screens)
        if currentDisplayKey.isEmpty {
            currentDisplayKey = fingerprint.identity.key
        }
        if displayTransitionActive == false {
            snapshotLayoutForCurrentDisplays()
            displayTransitionActive = true
            displaySettleAttempts = 0
        }
        wakeExpectedDisplayKey = currentDisplayKey
        scheduleDisplaySettle(after: Self.wakeDisplaySettle)
    }

    /// A normal display change settles in about a second; a wake takes longer
    /// because macOS brings the panels back one at a time.
    private func displaySettleDelay() -> TimeInterval {
        Date().timeIntervalSince(lastWakeAt) < Self.wakeWindow
            ? Self.wakeDisplaySettle
            : Self.normalDisplaySettle
    }

    private func scheduleDisplaySettle(after delay: TimeInterval) {
        displaySettleWork?.cancel()
        displayTransitionGeneration &+= 1
        let generation = displayTransitionGeneration
        displayFingerprintAtSchedule = DisplayFingerprint(screens: NSScreen.screens).signature
        let work = DispatchWorkItem { [weak self] in self?.settleDisplayChange(generation: generation) }
        displaySettleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Only a desk that has stopped changing is reconciled. A few reschedules
    /// cover a wake that takes a moment; after that the last reading is used,
    /// so a flickering panel cannot postpone the rescue forever.
    private func settleDisplayChange(generation: Int) {
        guard displayTransitionActive, displayTransitionGeneration == generation else { return }
        let fingerprint = DisplayFingerprint(screens: NSScreen.screens)
        if fingerprint.signature != displayFingerprintAtSchedule,
           displaySettleAttempts < Self.maximumDisplaySettleAttempts {
            displaySettleAttempts += 1
            scheduleDisplaySettle(after: displaySettleDelay())
            return
        }
        finishDisplayTransition(fingerprint)
    }

    private func finishDisplayTransition(_ fingerprint: DisplayFingerprint) {
        let newKey = fingerprint.identity.key
        let generation = displayTransitionGeneration
        WindowIndex.shared.refreshAsync { [weak self] discovered in
            guard let self, self.displayTransitionGeneration == generation else { return }
            let latestFingerprint = DisplayFingerprint(screens: NSScreen.screens)
            guard latestFingerprint.signature == fingerprint.signature else {
                self.scheduleDisplaySettle(after: self.displaySettleDelay())
                return
            }
            self.rebuildModel(from: discovered, announce: false)
            let previousKey = self.currentDisplayKey
            let expectedWakeKey = self.wakeExpectedDisplayKey
            self.wakeExpectedDisplayKey = nil

            // A laptop-only or otherwise partial topology can be stable for a
            // few seconds before an external display returns. Do not clamp
            // saved frames or rescue off-screen windows onto that temporary
            // layout: either action can permanently reduce their dimensions.
            if let expectedWakeKey, newKey != expectedWakeKey {
                MakiLog.index.notice(
                    "wake display set incomplete; deferred frame reconciliation expected=\(expectedWakeKey, privacy: .public) current=\(newKey, privacy: .public)"
                )
                self.currentDisplayKey = newKey
                self.lastSettledFingerprint = fingerprint.signature
                self.displayTransitionActive = false
                self.status = "Display layout is still reconnecting; windows were left in place"
                WindowOutlineController.shared.refresh()
                return
            }

            let shouldRestoreSnapshot = newKey != previousKey || expectedWakeKey == newKey
            let snapshot = shouldRestoreSnapshot ? self.displaySnapshots[newKey] : nil
            let restored = snapshot.map { self.restoreGroups(from: $0) } ?? 0
            // Anything still off-screen — a window of the display that went
            // away, or one no group owns — is pulled back. Its rescue frame is
            // never written back as the group's arrangement: the transition is
            // still active while `recallOffscreenWindows` runs.
            let recalled = self.recallOffscreenWindows()
            // A new desk with no saved layout takes the rescued positions as
            // its arrangement, so the old layout stays in its snapshot and
            // this one can be saved in turn. A desk with a snapshot keeps it,
            // even when none of its windows could be moved.
            if snapshot == nil, newKey != previousKey {
                self.adoptCurrentFramesAsArrangement()
            }
            self.currentDisplayKey = newKey
            self.lastSettledFingerprint = fingerprint.signature
            self.displayTransitionActive = false
            if snapshot != nil || newKey != previousKey {
                self.arrangementDirty = true
            }
            self.flushArrangement()
            if restored > 0 {
                self.status = "Layout restored for this display set"
            } else if recalled > 0 {
                self.status = "Recalled \(recalled) off-screen windows"
            }
            if self.showMiniMap { self.showMiniMapIfEnabled() }
            WindowOutlineController.shared.refresh()
        }
    }

    /// Saves every group's remembered frames under the display set they belong
    /// to. Only arrangements are saved: a window standing somewhere arbitrary
    /// is not a layout the user asked for.
    private func snapshotLayoutForCurrentDisplays() {
        guard currentDisplayKey.isEmpty == false else { return }
        var snapshot: [Int: [String: CGRect]] = [:]
        for (slot, group) in groups where group.frames.isEmpty == false {
            snapshot[slot] = group.frames
        }
        guard snapshot.isEmpty == false else { return }
        displaySnapshots[currentDisplayKey] = snapshot
        if displaySnapshotOrder.contains(currentDisplayKey) == false {
            displaySnapshotOrder.append(currentDisplayKey)
        }
        while displaySnapshotOrder.count > Self.maximumDisplaySnapshots {
            let oldest = displaySnapshotOrder.removeFirst()
            displaySnapshots.removeValue(forKey: oldest)
        }
    }

    /// Puts a returning display set's groups back where they were. Only live,
    /// normal windows are moved; a minimised member keeps its remembered frame
    /// for the next recall.
    private func restoreGroups(from snapshot: [Int: [String: CGRect]]) -> Int {
        var restored = 0
        for (slot, frames) in snapshot {
            guard var group = groups[slot] else { continue }
            group.frames = frames
            groups[slot] = group
            let (resolved, _) = resolveGroup(group)
            for (ref, window) in resolved {
                guard window.state == .normal, window.minimized == false,
                      let saved = frames[ref.id] else { continue }
                applyFrame(clampedToVisibleScreen(saved), to: windowInfo(for: window),
                           reason: "display layout restored", animate: false)
                restored += 1
            }
        }
        return restored
    }

    /// A desk with no saved layout takes the frames its windows were rescued
    /// to. The previous desk's arrangement is already in its own snapshot.
    private func adoptCurrentFramesAsArrangement() {
        for (slot, group) in groups {
            var updated = group
            for (index, window) in windows.enumerated() {
                guard let ref = ref(forModelWindowAt: index),
                      let member = group.members.firstIndex(where: { $0.matches(ref) })
                else { continue }
                let key = group.members[member].id
                updated.frames[key] = CGRect(x: window.x, y: window.y,
                                             width: window.width, height: window.height)
            }
            groups[slot] = updated
        }
    }

    /// A saved frame belongs to the display set it was taken on. When the set
    /// is back, this is the identity; when it is not, it keeps the window on
    /// the screen it is on now and shrinks only if that screen is smaller.
    private func clampedToVisibleScreen(_ frame: CGRect) -> CGRect {
        let screen = WindowController.screen(forAXFrame: frame)
        let area = WindowController.axVisibleFrame(for: screen)
        let size = TilingEngine.sizeFitting(frame.size, in: area)
        let x = min(max(frame.minX, area.minX), area.maxX - size.width)
        let y = min(max(frame.minY, area.minY), area.maxY - size.height)
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    private static let normalDisplaySettle: TimeInterval = 1.5
    private static let wakeDisplaySettle: TimeInterval = 8
    private static let wakeWindow: TimeInterval = 20
    private static let maximumDisplaySettleAttempts = 4
    private static let maximumDisplaySnapshots = 8

    /// Pulls windows left on a detached monitor back into the primary screen.
    /// Returns how many moved; during a display transition the rescue frames
    /// are not remembered as the group's arrangement.
    @discardableResult
    func recallOffscreenWindows() -> Int {
        let visibleFrames = NSScreen.screens.map { WindowController.axVisibleFrame(for: $0) }
        guard let primary = visibleFrames.first else { return 0 }
        var moved = 0
        for index in windows.indices {
            let frame = CGRect(x: windows[index].x, y: windows[index].y,
                               width: windows[index].width, height: windows[index].height)
            guard frame.width > 0, frame.height > 0 else { continue }
            let onScreen = visibleFrames.contains { visible in
                let hit = visible.intersection(frame)
                return hit.width >= 2 && hit.height >= 2
            }
            if onScreen { continue }
            guard let element = elements[windows[index].id],
                  let identity = frameIdentity(for: windows[index]) else { continue }
            let width = min(frame.width, primary.width)
            let height = min(frame.height, primary.height)
            let x = min(max(frame.minX, primary.minX), primary.maxX - width)
            let y = min(max(frame.minY, primary.minY), primary.maxY - height)
            let rect = CGRect(x: x, y: y, width: width, height: height)
            WindowController.setFrameAsync(rect, for: element, identity: identity)
            rememberArrangement(rect, ofModelWindowAt: index)
            windows[index].x = rect.minX
            windows[index].y = rect.minY
            windows[index].width = rect.width
            windows[index].height = rect.height
            moved += 1
        }
        if moved > 0 { status = "Recalled \(moved) off-screen windows" }
        return moved
    }

    // MARK: - Auto layout (golden spiral)

    /// Arranges the selected windows (or all of them when nothing is selected)
    /// into the golden-spiral positions, largest slot to the window with the most
    /// visual content. The score comes from asynchronous, downscaled captures so
    /// the main thread is never blocked. The spiral is capped at
    /// `TilingEngine.maxGoldenSpiralSlots` so the last slots never become sliver
    /// thin; any windows beyond the cap stay where they are. Each display is
    /// arranged in its own area, with its own cap.
    func autoLayout(selection: [ActionableWindow] = []) {
        if deferUntilFreshInventory({ [weak self] in guard let self else { return }; self.autoLayout(selection: selection) }) { return }
        clearPendingLayout()
        frameCommandEpoch &+= 1
        let candidates = selection.isEmpty ? arrangeableWindows() : validatedSelection(selection)
        guard !candidates.isEmpty else { return }

        let requests = candidates.compactMap { window -> WindowCapture.Request? in
            guard let id = window.windowID else { return nil }
            return WindowCapture.Request(key: window.id, windowID: id)
        }
        let commandEpoch = frameCommandEpoch

        contentAnalysisTask?.cancel()
        contentAnalysisTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let scores = await WindowCapture.scores(for: requests, maxDimension: 400)
            guard self.frameCommandEpoch == commandEpoch else { return }
            let scored = Self.byContentScore(candidates, scores: scores)
            Self.logContentOrder(scored, scores: scores, requested: requests.count)
            var targetsForRun: [LayoutTarget] = []
            var unplaced = 0
            for group in self.layoutGroups(for: scored) {
                let geometry = TilingEngine.layout(
                    .goldenSpiral, count: group.windows.count, in: group.screen.area,
                    gap: self.gap, minimums: self.layoutMinimums(for: group.windows))
                unplaced += geometry.unplacedCount
                for (index, frame) in geometry.frames.enumerated()
                    where TilingEngine.LayoutGeometry.isPlaced(frame) {
                    targetsForRun.append(LayoutTarget(
                        window: self.windowInfo(for: group.windows[index]),
                        frame: frame, area: group.screen.area))
                }
            }
            self.raiseToFront(scored)
            self.contentAnalysisTask = nil
            let total = targetsForRun.count + unplaced
            let layoutGap = self.gap
            self.applyLayout(targetsForRun, reason: "auto layout (golden spiral)",
                             gap: layoutGap) { [weak self] verdict in
                guard let self else { return }
                guard verdict.isClean == false || unplaced > 0
                    || verdict.placed < total else { return }
                var text = "Golden spiral placed \(verdict.placed) of \(total) windows"
                if verdict.isClean == false { text += " · \(verdict.summary)" }
                if unplaced > 0 { text += " · \(unplaced) did not fit" }
                self.status = text
            }
        }
    }

    /// Orders windows by how much there is to look at, most first: the capture
    /// score when there is one, otherwise the window area — so with no Screen
    /// Recording permission the biggest window still wins the widest slot.
    /// Ties fall back to area and then to the window id, so the same set always
    /// produces the same order (a recall that runs twice must not shuffle).
    /// Pure, so the ordering is unit-tested without capturing anything.
    static func byContentScore(_ windows: [ActionableWindow], scores: [String: Double]) -> [ActionableWindow] {
        func area(_ window: ActionableWindow) -> Double { Double(window.frame.width * window.frame.height) }
        func score(_ window: ActionableWindow) -> Double { scores[window.id] ?? area(window) }
        return windows.sorted { lhs, rhs in
            let left = score(lhs), right = score(rhs)
            if left != right { return left > right }
            let leftArea = area(lhs), rightArea = area(rhs)
            if leftArea != rightArea { return leftArea > rightArea }
            return lhs.id < rhs.id
        }
    }

    /// Writes the golden order and the numbers behind it to the unified log, so
    /// the choice can be checked against what is actually on screen:
    ///
    ///     log show --last 10m --predicate 'process == "MakiDesk"'
    ///
    /// `requested` is how many windows we asked a score for; fewer scores mean
    /// some window fell back to its area (no Screen Recording permission, or a
    /// window that is not on this desktop).
    private static func logContentOrder(_ windows: [ActionableWindow], scores: [String: Double], requested: Int) {
        let parts = windows.enumerated().map { index, window -> String in
            let area = Int(window.frame.width * window.frame.height)
            let score = scores[window.id].map { String(format: "%.1f", $0) } ?? "area \(area)"
            return "#\(index + 1) \(window.appName) \(score)"
        }
        NSLog("MakiDesk golden order (%d/%d measured): %@",
              scores.count, requested, parts.joined(separator: " | "))
    }

    // MARK: - Intelligent layout (T18)

    /// Asks the advisor which of the two presets suits the windows and either
    /// offers the suggestion or applies it, per `layoutAsksFirst`. The measure
    /// comes from the same asynchronous captures the golden spiral uses, so the
    /// main thread is never blocked; without Screen Recording there is no
    /// measure and the advisor falls back to the grid.
    ///
    /// Asking twice is how an offer is accepted: while one is waiting, calling
    /// this again applies it rather than computing a new one, and so does
    /// `acceptPendingLayout()` from the menu.
    func suggestLayout(selection: [ActionableWindow] = []) {
        if deferUntilFreshInventory({ [weak self] in guard let self else { return }; self.suggestLayout(selection: selection) }) { return }
        if pendingLayout != nil {
            frameCommandEpoch &+= 1
            acceptPendingLayout()
            return
        }
        frameCommandEpoch &+= 1
        let set = selection.isEmpty ? arrangeableSet() : ArrangeableSet(windows: validatedSelection(selection))
        let candidates = set.windows
        guard !candidates.isEmpty else {
            HUDController.shared.show(HUDMessage.nothingToArrange)
            return
        }
        let requests = candidates.compactMap { window -> WindowCapture.Request? in
            guard let id = window.windowID else { return nil }
            return WindowCapture.Request(key: window.id, windowID: id)
        }
        let subjects = candidates.map { layoutSubject(for: $0) }
        let commandEpoch = frameCommandEpoch

        contentAnalysisTask?.cancel()
        contentAnalysisTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let scores = await WindowCapture.scores(for: requests, maxDimension: 400)
            guard self.frameCommandEpoch == commandEpoch else { return }
            let measure = ContentMeasure(scores: scores)
            let advice = LayoutAdvisor.advise(subjects, measure: measure, priors: self.layoutPriors)
            Self.logLayoutAdvice(advice, measure: measure, requested: requests.count)
            if self.layoutAsksFirst {
                self.offer(advice, to: set)
            } else {
                self.apply(advice, to: set)
            }
        }
    }

    /// Applies the suggestion the advisor made, when one is still waiting (T18).
    func acceptPendingLayout() {
        guard let advice = pendingLayout else { return }
        let set = pendingLayoutSet
        clearPendingLayout()
        apply(advice, to: set)
    }

    /// Takes back the offer, without arranging anything.
    func dismissPendingLayout() {
        guard pendingLayout != nil else { return }
        clearPendingLayout()
    }

    private func clearPendingLayout() {
        pendingLayoutTimer?.invalidate()
        pendingLayoutTimer = nil
        pendingLayout = nil
        pendingLayoutSet = ArrangeableSet()
    }

    /// Shows what the advisor proposes, with the reason, and lets the offer
    /// lapse. Running the command again inside that time accepts it — the HUD is
    /// passive on purpose, so this is the one way to say yes without a click
    /// landing on a window that must not take focus.
    private func offer(_ advice: LayoutAdvice, to set: ArrangeableSet) {
        pendingLayout = advice
        pendingLayoutSet = set
        pendingLayoutTimer?.invalidate()
        pendingLayoutTimer = Timer.scheduledTimer(withTimeInterval: Self.layoutOfferSeconds, repeats: false) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.clearPendingLayout() }
        }
        HUDController.shared.show(
            HUDMessage.layoutSuggested(layout: advice.layout.label,
                                       summary: Self.layoutSummary(set),
                                       reason: advice.reason),
            overrideDuration: Self.layoutOfferSeconds
        )
    }

    /// How long a suggestion waits to be accepted (T18).
    static let layoutOfferSeconds: TimeInterval = 8

    /// Arranges the candidate windows the way `advice` says, the window the
    /// advisor picked in the largest slot. Every move goes through `applyFrame`,
    /// so the arrangement it makes is the one a recall restores (T15).
    private func apply(_ advice: LayoutAdvice, to set: ArrangeableSet) {
        let windows = set.windows
        guard !windows.isEmpty else { return }
        // This command is the current work; a finished analysis must not cancel
        // it when the per-window writes call `applyFrame`.
        contentAnalysisTask = nil
        // The same advice, applied per display: the grid and the spiral fill
        // each screen's own area, and the content layout distributes each
        // screen's weights. A lead window only leads on the screen it is on.
        let groups = layoutGroups(for: windows)
        guard !groups.isEmpty else { return }
        var targetsForRun: [LayoutTarget] = []
        var placedWindows: [ActionableWindow] = []
        var unplacedCount = 0
        var usedFallback = false

        for group in groups {
            var ordered = group.windows
            var weightsForOrder: [Double] = []

            if advice.layout == .content, let weights = advice.weights {
                ordered = Self.orderedByWeight(group.windows, weights: weights)
                weightsForOrder = ordered.map { weights[$0.id] ?? 1 }
            } else if let lead = advice.leadID,
                      let index = ordered.firstIndex(where: { $0.id == lead }) {
                let window = ordered.remove(at: index)
                ordered.insert(window, at: 0)
            }

            let preset: LayoutPreset = advice.layout == .content && weightsForOrder.isEmpty
                ? .grid
                : advice.layout
            let geometry = TilingEngine.layout(
                preset, count: ordered.count, in: group.screen.area, gap: gap,
                weights: weightsForOrder, minimums: layoutMinimums(for: ordered))
            usedFallback = usedFallback || geometry.fallback
            unplacedCount += geometry.unplacedCount
            for (index, frame) in geometry.frames.enumerated()
                where TilingEngine.LayoutGeometry.isPlaced(frame) {
                targetsForRun.append(LayoutTarget(
                    window: windowInfo(for: ordered[index]),
                    frame: frame, area: group.screen.area))
                placedWindows.append(ordered[index])
            }
        }
        raiseToFront(placedWindows)
        let total = targetsForRun.count + unplacedCount
        let layoutLabel = advice.layout.label
        applyLayout(targetsForRun, reason: "auto layout (\(layoutLabel.lowercased()))",
                    gap: gap) { [weak self] verdict in
            guard let self else { return }
            var reason = advice.reason
            if verdict.isClean == false { reason += " · \(verdict.summary)" }
            if unplacedCount > 0 {
                reason += " · \(unplacedCount) did not fit"
            } else if usedFallback {
                reason += " · reduced to fit"
            }
            self.status = "\(layoutLabel) · \(verdict.placed) of \(total) windows"
            HUDController.shared.show(HUDMessage.layoutApplied(
                layout: layoutLabel, summary: Self.layoutSummary(set), reason: reason))
        }
    }

    /// Heaviest first, stable on the window id so the same set and weights give
    /// the same frames (T30).
    static func orderedByWeight(_ windows: [ActionableWindow],
                                weights: [String: Double]) -> [ActionableWindow] {
        windows.sorted { lhs, rhs in
            let left = weights[lhs.id] ?? 0, right = weights[rhs.id] ?? 0
            if left != right { return left > right }
            return lhs.id < rhs.id
        }
    }

    /// Everything the advisor may look at, gathered without reading the content:
    /// the app, the bundle, the title and how big the window is.
    private func layoutSubject(for window: ActionableWindow) -> LayoutSubject {
        LayoutSubject(
            id: window.id,
            appName: window.appName,
            bundleId: NSRunningApplication(processIdentifier: window.pid)?.bundleIdentifier,
            title: window.title,
            area: Double(window.frame.width * window.frame.height)
        )
    }

    /// Writes what the advisor decided, and why, to the unified log so a choice
    /// can be checked against what is on screen:
    ///
    ///     log show --last 10m --predicate 'process == "MakiDesk"'
    private static func logLayoutAdvice(_ advice: LayoutAdvice, measure: ContentMeasure, requested: Int) {
        NSLog("MakiDesk layout advice (%d/%d measured): %@ — %@",
              measure.scores.count, requested, advice.layout.label, advice.reason)
    }

    // MARK: - Content-weighted layout (T30)

    /// Lays the selected windows (or every window in view) out with areas
    /// proportional to their weight: the app kind's prior times a factor from
    /// the same content measure the golden spiral uses. Needs three windows;
    /// without Screen Recording it still works, from the priors alone.
    func contentLayout(selection: [ActionableWindow] = []) {
        if deferUntilFreshInventory({ [weak self] in guard let self else { return }; self.contentLayout(selection: selection) }) { return }
        clearPendingLayout()
        frameCommandEpoch &+= 1
        let set = selection.isEmpty ? arrangeableSet() : ArrangeableSet(windows: validatedSelection(selection))
        let targets = set.windows
        guard targets.count >= 3 else {
            status = "Content layout needs at least 3 windows"
            HUDController.shared.show(HUDMessage.contentNeedsThreeWindows)
            return
        }
        let requests = targets.compactMap { window -> WindowCapture.Request? in
            guard let id = window.windowID else { return nil }
            return WindowCapture.Request(key: window.id, windowID: id)
        }
        let subjects = targets.map { layoutSubject(for: $0) }
        let commandEpoch = frameCommandEpoch

        contentAnalysisTask?.cancel()
        contentAnalysisTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let scores = await WindowCapture.scores(for: requests, maxDimension: 400)
            guard self.frameCommandEpoch == commandEpoch else { return }
            let measure = ContentMeasure(scores: scores)
            let weights = LayoutAdvisor.weights(subjects, measure: measure, priors: self.layoutPriors)
            // One treemap per display: the weights are global, the area is the
            // screen each window is on, and the order is that screen's alone.
            let groups = self.layoutGroups(for: targets)
            var targetsForRun: [LayoutTarget] = []
            var placedWindows: [ActionableWindow] = []
            var unplaced = 0
            var usedFallback = false
            for group in groups {
                let ordered = Self.orderedByWeight(group.windows, weights: weights)
                let geometry = TilingEngine.layout(
                    .content, count: ordered.count, in: group.screen.area, gap: self.gap,
                    weights: ordered.map { weights[$0.id] ?? 1 },
                    minimums: self.layoutMinimums(for: ordered))
                usedFallback = usedFallback || geometry.fallback
                unplaced += geometry.unplacedCount
                for (index, frame) in geometry.frames.enumerated()
                    where TilingEngine.LayoutGeometry.isPlaced(frame) {
                    targetsForRun.append(LayoutTarget(
                        window: self.windowInfo(for: ordered[index]),
                        frame: frame, area: group.screen.area))
                    placedWindows.append(ordered[index])
                }
            }
            if !selection.isEmpty { self.raiseToFront(placedWindows) }
            Self.logContentWeights(placedWindows, weights: weights, scores: scores,
                                   requested: requests.count)
            self.contentAnalysisTask = nil
            let total = targetsForRun.count + unplaced
            let layoutGap = self.gap
            self.applyLayout(targetsForRun, reason: "content layout",
                             gap: layoutGap) { [weak self] verdict in
                guard let self else { return }
                var text = "Content layout: \(verdict.placed) of \(total) windows"
                if verdict.isClean == false { text += " · \(verdict.summary)" }
                if unplaced > 0 {
                    text += " · \(unplaced) did not fit"
                } else if usedFallback {
                    text += " · reduced to fit"
                }
                self.status = text
                HUDController.shared.show(HUDMessage.contentApplied(
                    summary: Self.layoutSummary(set)))
            }
        }
    }

    /// Writes the weights to the unified log, so a treemap can be checked
    /// against what is actually on screen:
    ///
    ///     log show --last 10m --predicate 'process == "MakiDesk"'
    private static func logContentWeights(_ windows: [ActionableWindow],
                                          weights: [String: Double],
                                          scores: [String: Double],
                                          requested: Int) {
        let parts = windows.enumerated().map { index, window -> String in
            let weight = weights[window.id].map { String(format: "%.2f", $0) } ?? "-"
            let score = scores[window.id].map { String(format: "%.1f", $0) } ?? "no score"
            return "#\(index + 1) \(window.appName) w=\(weight) s=\(score)"
        }
        NSLog("MakiDesk content weights (%d/%d measured): %@",
              scores.count, requested, parts.joined(separator: " | "))
    }

    // MARK: - Direct manipulation (menu)

    func moveSelected(dx: Double, dy: Double, scale: CGFloat) {
        guard let id = selectedID, let index = windows.firstIndex(where: { $0.id == id }) else { return }
        move(windowAt: index, to: CGPoint(x: windows[index].x + dx / scale, y: windows[index].y + dy / scale))
    }

    func moveSelected(to point: CGPoint) {
        guard let id = selectedID, let index = windows.firstIndex(where: { $0.id == id }) else { return }
        move(windowAt: index, to: point)
    }

    func alignToGrid(size: Double, gap: Double) {
        let spacing = max(1, size + gap)
        for index in windows.indices {
            let x = (windows[index].x / spacing).rounded() * spacing
            let y = (windows[index].y / spacing).rounded() * spacing
            move(windowAt: index, to: CGPoint(x: x, y: y))
        }
        status = "Aligned \(windows.count) windows to \(Int(size)) px grid"
    }

    /// Tiles the selected windows — or every window **in view**, when nothing is
    /// selected — in a grid sized to the number of windows being placed, not to
    /// the total. Minimised, hidden and full-screen windows are left where they
    /// are (T18/T24), so a tile is never handed to a window nobody can see; the
    /// feedback says how many were placed and why there were not more.
    func tileOnScreen(gap: Double, selection: [ActionableWindow] = []) {
        if deferUntilFreshInventory({ [weak self] in guard let self else { return }; self.tileOnScreen(gap: gap, selection: selection) }) { return }
        // An explicit layout command settles the question: nothing the advisor
        // proposed is still waiting to be accepted.
        clearPendingLayout()
        let set = selection.isEmpty ? arrangeableSet() : ArrangeableSet(windows: validatedSelection(selection))
        let targets = set.windows
        guard !targets.isEmpty else {
            HUDController.shared.show(HUDMessage.nothingToArrange)
            return
        }
        // One grid per display, in that display's own area. `NSScreen.main` is
        // not the area: the command arranges the windows where they already
        // are, it does not gather them onto the focused display.
        let groups = layoutGroups(for: targets)
        guard !groups.isEmpty else {
            HUDController.shared.show(HUDMessage.nothingToArrange)
            return
        }
        var targetsForRun: [LayoutTarget] = []
        var placedWindows: [ActionableWindow] = []
        var unplaced = 0
        var usedFallback = false
        for group in groups {
            let geometry = TilingEngine.layout(
                .grid, count: group.windows.count, in: group.screen.area, gap: gap,
                minimums: layoutMinimums(for: group.windows))
            usedFallback = usedFallback || geometry.fallback
            unplaced += geometry.unplacedCount
            for (index, frame) in geometry.frames.enumerated()
                where TilingEngine.LayoutGeometry.isPlaced(frame) {
                // *Tile* is the explicit way to re-dispose: the arrangement it
                // just made is what a recall restores from now on (T15).
                targetsForRun.append(LayoutTarget(
                    window: windowInfo(for: group.windows[index]),
                    frame: frame, area: group.screen.area))
                placedWindows.append(group.windows[index])
            }
        }
        if !selection.isEmpty { raiseToFront(placedWindows) }
        let total = targetsForRun.count + unplaced
        applyLayout(targetsForRun, reason: "tiled", gap: gap) { [weak self] verdict in
            guard let self else { return }
            var text = "Tiled \(verdict.placed) of \(total) windows with \(Int(gap)) px gap"
            if verdict.isClean == false { text += " · \(verdict.summary)" }
            if unplaced > 0 {
                text += " · \(unplaced) did not fit"
            } else if usedFallback {
                text += " · reduced to fit"
            }
            self.status = text
            HUDController.shared.show(HUDMessage.gridApplied(summary: Self.layoutSummary(set)))
        }
    }

    private func move(windowAt index: Int, to point: CGPoint) {
        guard index < windows.count else { return }
        cancelLayoutDrift()
        windows[index].x = point.x
        windows[index].y = point.y
        guard let element = elements[windows[index].id],
              let identity = frameIdentity(for: windows[index]) else { return }
        // Serialized with keyboard animations for the same window; the write
        // happens off the pointer's event path.
        WindowController.setPositionAsync(point, for: element, identity: identity)
        // A drag on the mini map is a manual move like any other: it counts as
        // where the group's window is now (T15).
        rememberArrangement(CGRect(x: point.x, y: point.y,
                                   width: windows[index].width, height: windows[index].height),
                            ofModelWindowAt: index)
    }

}

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
    }

}
