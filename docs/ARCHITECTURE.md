# MakiDesk — architecture

MakiDesk is a SwiftPM executable for macOS 26+ with no Xcode project. It runs as
an `.accessory` menu-bar app and controls the **real** windows of other apps; it
never draws a separate desktop or mirrors their content as a workspace.

- [Process model](#process-model)
- [Modules](#modules)
- [Window discovery and control](#window-discovery-and-control)
- [Layout engines](#layout-engines)
- [Window switcher](#window-switcher)
- [Persistence](#persistence)
- [Panels and settings](#panels-and-settings)
- [Permissions](#permissions)
- [Dependencies](#dependencies)
- [Tests](#tests)
- [Design notes](#design-notes)
- [Known constraints](#known-constraints)

## Process model

- `MakiDeskApp` is a SwiftUI `App` with a `MenuBarExtra` and a `Settings`
  scene. It sets the activation policy to `.accessory` (no Dock icon) and
  starts the stores and monitors in `init`.
- Panels are `NSPanel`s or `NSWindow`s with `NSHostingView`/AppKit content:
  the window switcher, notes, clipboard, shelf, shortcuts reference, HUD,
  overlay and peek. Settings is the SwiftUI scene.
- MakiDesk is one process; Notes, Terminal, Docker, Browser, BLE and Homebrew are separate
  helper apps. Notes runs the shared executable in its own process with an
  independent `NotesStore`; state lives in `WorkspaceStore` (windows, groups,
  scenes, settings),
  `NotesStore`, `ClipboardHistory`, `ShelfController`, `SystemMonitor` and
  Docker's `DockerStore` in its own process.

## Modules

| File                                                                                                            | Responsibility                                                                                                                                                          |
| --------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `MakiDeskApp.swift`                                                                                             | Menu bar, app delegate, first-run Settings bridge, lifecycle.                                                                                                           |
| `WorkspaceStore.swift`                                                                                          | Central observable state: settings, window list, groups, focus, layout commands, status, colours, reset.                                                                |
| `WindowController.swift`                                                                                        | Accessibility wrappers: discovery, frontmost window, frames, capabilities, full screen, screens.                                                                        |
| `WindowIndex.swift`                                                                                             | Cached window index with AX/workspace/screen observers; stable identity.                                                                                                |
| `WindowOutlineController.swift`, `FocusBorder.swift`                                                            | Click-through focus-border panel and its pure geometry.                                                                                                                 |
| `PointerEffect.swift`, `PointerEffectController.swift`, `PointerEffectSurface.swift`                            | Pointer pulse, five presentation styles and click ripple: pure trail/display rules; one click-through panel per display; no permission, no logged coordinates.          |
| `WindowCapture.swift`                                                                                           | ScreenCaptureKit previews and the edge-energy content measure.                                                                                                          |
| `TilingEngine.swift`                                                                                            | Pure geometry: ladders, halves, quarters, grid, golden spiral, squarified treemap.                                                                                      |
| `DisplayLayoutIdentity.swift`                                                                                   | Pure display identity and settle fingerprint: which desk a saved layout belongs to, and whether it has stopped changing.                                                |
| `LayoutAdvisor.swift`                                                                                           | Pure advisor: window kinds, content measure, priors, suggested preset, reasons.                                                                                         |
| `WindowPalette.swift`                                                                                           | `⌥⇥` / `⌥Space` switcher and search, preview cards, applications shelf, groups column, layout buttons.                                                                  |
| `InstalledApplications.swift`                                                                                   | Installed `.app` inventory and pure matching for the palette shelf; own worker queue, small in-memory cache.                                                            |
| `PaletteMath.swift`                                                                                             | Expression parser for the search field: arithmetic, percentages and the closed unit table; pure, locale-aware separators, no I/O.                                       |
| `KeyboardFramePreview.swift`                                                                                    | Keyboard window commands: previews the ⌃⌥ arrow and chord frame and applies it on release.                                                                                     |
| `WindowDrag.swift`, `WindowDragInputTap.swift`, `DragActivator.swift`, `MacOSTiling.swift`                    | Existing live snap preview plus opt-in ⌥ drag-from-anywhere event tap and macOS tiling detection.                                                                         |
| `GroupStore.swift`, `WindowGroup.swift`, `GroupRenamePrompt.swift`                                              | Groups: members, names, arrangement, persistence.                                                                                                                       |
| `WindowScene.swift`, `WorkspaceStore` (focus)                                                                   | Scene/focus state, send-away and undo.                                                                                                                                  |
| `PeekController.swift`, `PeekPanel.swift`                                                                       | Designated-window overlay and hold state machine.                                                                                                                       |
| `HUDController.swift`                                                                                           | Small passive feedback panel.                                                                                                                                           |
| `ActiveDisplay.swift`                                                                                           | Which display the cards and on-demand panels follow: the newest window focus or pointer move, with a pure newest-wins rule.                                             |
| `MiniMapController.swift`                                                                                       | Transient real-window overview overlay.                                                                                                                                 |
| `CornerPlacement.swift`                                                                                         | Pure corner rule shared by the mini map and the timer card: keep the corner, step aside for the checklist, stay on the display.                                         |
| `ChecklistModel.swift`, `ChecklistPanel.swift`                                                                  | Checklist card: items, rules and persistence; the always-on panel.                                                                                                      |
| `TimerModel.swift`, `TimerPanel.swift`                                                                          | Timers: deadlines, text formats and parser, proximity rule; the countdown card and the input field.                                                                     |
| `SystemMetrics.swift`                                                                                           | Disk space (Finder parity, `statfs` fallback), machine CPU ticks and the `libproc` process snapshot; decimal formatting.                                                |
| `SystemAlertPolicy.swift`                                                                                       | Pure sustained-load rule: duration, hysteresis, cooldown, snooze, and when load is attributed to unreadable system processes.                                           |
| `SystemMonitor.swift`                                                                                           | Owner of the disk and CPU timers, the menu-bar figure, the System menu values and the notices; one utility queue, main-actor publishing.                                |
| `ListeningPorts.swift`                                                                                          | Pure `lsof -Fpcn` parser, injectable reader, list model; reads on open/refresh, never polls.                                                                            |
| `PortsWindow.swift`                                                                                             | Ports window: filter, addresses, confirmed `SIGTERM` termination.                                                                                                       |
| `SystemNotifier.swift`                                                                                          | Opt-in `UNUserNotificationCenter` copy of a notice; permission asked only when the option is switched on.                                                               |
| `KeyboardSoundController.swift`                                                                                | Opt-in listen-only key phase tracking, bounded event handoff, synthesized presets, sound pack import and mixed audio playback.                                               |
| `ShortcutManager.swift`                                                                                         | Carbon global hot keys; these registrations remain independent of the optional keyboard-sound event tap.                                                                |
| `NotesStore.swift`                                                                                              | Notes, drafts, session, external-file baselines, Trash.                                                                                                                 |
| `Confirmation.swift`                                                                                            | The modals as values: one wording, one presenter; no file builds an `NSAlert` by hand.                                                                                  |
| `StoredJSONFile.swift`                                                                                          | The JSON-file mechanics four stores repeated: the path, the atomic write, the quarantine of an unreadable file.                                                         |
| `NotesPanelViews.swift`                                                                                         | The note panel's leaf views: drop target, split and divider, toolbar buttons, table row.                                                                                |
| `NotesMarkdownTable.swift`                                                                                      | One Markdown table renderer: the formatter and the rewrite serializer both use it, so they cannot disagree on widths again.                                             |
| `NotesStore.swift`                                                                                              | Notes window, sidebar, toolbar, tab recency, persistence and legacy anchoring.                                                                                          |
| `NotesEditor.swift`                                                                                             | TextKit 1 text view and line-number ruler.                                                                                                                              |
| `NotesSyntax.swift`, `NotesGrammarQueries.swift`                                                                | Syntax configuration, captures, colours, highlighter.                                                                                                                   |
| `ClipboardHistory.swift`, `ClipboardPanel.swift`                                                                | In-memory text and image history, pasteboard poll, image budget and pins, picker.                                                                                       |
| `QRCodeTool.swift`                                                                                              | Core Image QR generation with contrast-checked colors and rounded style, Vision QR reading, image clipboard/file input and themed utility window.                         |
| `ColorSampler.swift`, `ColorSamplerHistoryEditor.swift`                                                        | Screen point sampling and sRGB conversion, configured-format clipboard copy, and a session-only recent-color editor that reuses the clipboard-format setting.             |

QR foreground and background controls use the ColorSelector Swift package with
alpha disabled; the existing contrast check and generation invalidation stay
owned by `QRCodeToolModel`. The color sampler retains up to 12 distinct recent
values in memory for the current process. The Settings editor binds one draft
to ColorSelector; copying the draft uses the existing output-format preference
and adds the result to that session list. Neither the sample list nor edits are
written to disk.
| `ShelfController.swift`, `ShelfShake.swift`                                                                     | Drag shelf, file promises, Quick Look, drag out, shake detector.                                                                                                        |
| `ScreenshotLibrary.swift`                                                                                       | Screenshot inventory, Quick Look, native file drags, configurable grid, sorting, date groups and file operations.                                                       |
| `MarkupModel.swift`                                                                                             | Pure screenshot markup: arrow, rectangle, pen, highlighter, text label and pixel mosaic, rendered into pixels for both the preview and the saved file.                  |
| `MarkupCrop.swift`                                                                                              | Pure crop: the capture is replaced and every mark is mapped into the new space, dropped when it falls outside.                                                          |
| `ScreenshotAnnotationController.swift`                                                                          | Area, window or whole-display capture → in-place annotation editor (marks, text, crop) → PNG on the shelf and on the clipboard.                                         |
| `ScreenRecordingController.swift`                                                                               | Area recording to an H.264 movie: `SCStream` → `AVAssetWriter`, pause with retimed frames, system audio, menu-bar control, `.mov` on the shelf.                         |
| `ShortcutsWindow.swift`                                                                                         | Searchable keyboard-shortcut reference.                                                                                                                                 |
| `SettingsView.swift`                                                                                            | Tabbed settings, permissions, diagnostics, reset.                                                                                                                       |
| `SettingsKey.swift`                                                                                             | Every `UserDefaults` key, spelled once; a test fails on any literal written outside it.                                                                                 |
| `CommandRouter.swift`                                                                                           | The dispatcher's pure questions: ladder axis, logical frame, golden cycle, label. Tested without a window.                                                              |
| `MakiSignpost.swift`                                                                                            | The Instruments intervals: a frame write, a recognition request. Cheap when nobody is recording, no content in them.                                                    |
| `FloatingPanel.swift`                                                                                           | The panel base class: a subclass names its style (utility, keyOverlay, passive, readOnly) instead of overriding the same three members.                                 |
| `HUDMessage.swift`, `HUDMessages.swift`                                                                         | What a notice says, as a value; the capture family's sentences are written once and checked by a test.                                                                  |
| `UtilityBarController.swift`, `UtilityBarView.swift`                                                            | The utility bar's panel and lifecycle: pointer reveal with a 10 Hz sample while enabled, pin, overflow menu, keyboard session, capture exclusion.                       |
| `BarReveal.swift`, `BarLayout.swift`, `BarItemCatalog.swift`, `BarConfiguration.swift`, `UtilityBarModel.swift` | Pure rules for when the bar opens and retreats, what fits, which commands it offers, the hand-editable buttons file, and the info text; no AppKit or Accessibility I/O. |
| `TerminalClient.swift`                                                                                          | The MakiDesk side of the terminal helper: launch, one Unix-socket connection, handshake, retries and notices; no socket work on the main thread.                        |
| `DockerClient.swift`                                                                                            | The MakiDesk side of the Docker helper: launch, one socket, handshake, theme notifications and the `openExec` bridge to the terminal.                                   |
| `Docker/`                                                                                                       | The separate `MakiDockerCore`/`MakiDeskDocker` package: CLI JSON models and parsers, Compose grouping, prune plan, window, logs/stats/inspect and settings.             |
| `Browser/`                                                                                                       | The separate `MakiBrowser`/`MakiDeskBrowser` app: MRU vertical tabs with the 24/48 h lifecycle, icon rail, address overlay with local history, content blocker, favicon tint and on-device summaries.                                      |
| `BLE/`                                                                                                           | The separate CoreBluetooth scanner app: explicit bounded scans, advertisement-derived metadata, per-peripheral in-memory GATT cache, explicit reads, persistent selected-device connection and Bluetooth SIG UUID labels/icons. |
| `Settings.swift`                                                                                                | Typed reads and the declared defaults; `register(defaults:)` is built from the same table, so "unset" and "the default" are one value.                                  |
| `Theme.swift`, `MenuBarIcon.swift`                                                                              | Palette themes and the menu-bar glyph.                                                                                                                                  |
| `LegacyMigration.swift`                                                                                         | One-time migration from the project's previous name.                                                                                                                    |
| `CanvasCore.swift`                                                                                              | Legacy geometry/helpers from the earlier canvas prototype; no longer referenced by the live app.                                                                        |

## Window discovery and control

`WindowIndex` owns the cache. It reads `CGWindowList`/Accessibility, filters to
real windows (normal window level, a frame, an accessibility window), and keeps
a stable identity across title changes where possible. `WindowController`
provides the AX operations and verifies a frame after setting it; apps that
clamp or ignore a size are retried and reported (the T27 behaviour).

AX move/resize events keep one pending geometry read per window. A burst is
flushed after a fixed debounce, and frame reads run on a serial utility queue;
newer events replace pending work, while stale results are discarded before
the cache and UI are updated. Change and focus notifications share a fixed
debounce window so a noisy event source cannot keep postponing publication.
Matching AX and `NSWorkspace` app-activation events share one immediate focus
refresh; the existing delayed focus publication still runs.

`WindowOutlineController` draws the focus border in a transparent,
click-through panel at the target window's level. Other apps' windows arrive
through `WindowIndex`'s focus events and coalesced geometry results. During a
drag, the border follows Window Server bounds until release; ordinary geometry
updates reuse the frame read by the index. MakiDesk's own windows come from the
key/main window and the `NSWindow` move, resize and focus notifications.
`FocusBorder` owns the outset and corner arithmetic and is tested without a
window server.

`FocusDimController` (T62) dims everything outside the focused window with one
click-through panel per display at the ordinary window level, ordered under the
target with `order(.below, relativeTo:)`. The relationship is the stacking
order, so a window that moves or resizes needs no update and no frame is read.
`FocusDim` owns the anchor rules — which display is lit, the topmost window of a
display, the lowest window of the frontmost app, the focused window but only
when it still belongs to the app in front, and the drift rule — and is tested
without a window server. That last check matters: a focus read that lands after
the user has already moved to another app names the previous app's window, and
anchoring there would keep the app that just lost the focus lit over the veil. A fixed set of windows (`FocusDim.Source
.selection`, T62 phase 2) would light everything between its windows if it were
anchored as it stands, so the set is brought forward first, once per pick, the
way the switcher and the groups activate a window: macOS keeps the active app's
windows above the others, so activating the apps is the only public way to lift
a background window (Accessibility's raise reports success and changes nothing).
The picks are activated in reverse pick order, which leaves the first pick in
front and the set contiguous at the top; the veil then anchors under the lowest
of them on each display, with no geometry and no hole to track. The activation is
postponed while the switcher is open — it would take the keyboard away from it —
and completed by `WindowPalette.hide()` and by the drift check; a window the user
activates from the switcher is queued as the last step, so the set lands under it
and the keyboard ends where they chose. It is never repeated for the same set, so
choosing another app later is not fought. The set is
`WorkspaceStore.veilSelection`, filled by ⌥-clicking cards in the switcher (or
⌥K on the highlighted one) and toggled through the pure `FocusDim.toggled`,
which keeps pick order because _Only the active display_ reads the first pick.
It is session state, resolved against the current snapshot by stable identity; a
minimised window is skipped while it is in the Dock, a window that is gone cannot
be anchored to, and an empty plan takes the veil down. The
selection mode is planned before the focus is read: it does not depend on which
window or app has the keyboard, so it also holds while the switcher or another
MakiDesk panel is in front. A one-second drift check runs only while the
veil is up and re-orders the panel when it has slipped above its anchor; a
pending fade-out is invalidated by generation, so a veil that comes back before
it ends is not ordered out from under the new one.

The `WorkspaceStore` reads the index freshly before a command (`syncNow`) and
keeps a model for the palette/overlay. It never assumes that a window found a
moment ago is still there.

`WindowDragInputTap` owns the opt-in drag-from-anywhere path. It installs an
active Core Graphics event tap on a dedicated run-loop thread only while the
user setting and Input Monitoring permission are both active. On an ⌥ mouse-down
it does one bounded AX hit test and raise; if the pointer crosses the drag
threshold, it converts the first drag event into a title-bar press and translates
subsequent drag/up coordinates. Recognized draggable content roles (icons,
images, rows, cells and links) and the title-bar control corner pass through; a
click without movement is replayed. The tap does not run global discovery or UI
work. It also owns the physical ⌥ state from `flagsChanged`, so preview and
release do not depend on AppKit's view of the rewritten mouse events.
`KeyboardFramePreview` holds the keyboard command preview. Each ⌃⌥ arrow press
or chord moves its preview, and `WorkspaceStore` applies the final frame once the
chord's modifiers and both arrow keys read as up (`ArrowChord.systemKeyIsDown`,
no Input Monitoring). A preview is dropped, not applied, when another app becomes
frontmost. The overlay is `makeFramePreviewPanel`, shared with the drag snap.
`WindowDrag` owns the theme-matched preview and reuses `TilingEngine.dragZone`;
`WorkspaceStore` applies the final frame after a short nonblocking handoff for
the native mouse-up, guarded by both the command epoch and gesture generation.
The preview and final snap use the physical pointer coordinate from the same
event tap stream. The store reads the actual AX frame off-main after native
mouse-up only as the source for screen-aware position/size write ordering and
verification. Releasing ⌥ before mouse-up leaves the native free-drag position.
When this feature is enabled,
`WorkspaceStore` temporarily disables macOS Option tiling and restores it when
the feature is disabled. A manual change in Settings clears the restore marker
and takes precedence. Startup reconciles the marker after an interrupted run.

## Layout engines

All layout maths is pure and unit-tested:

- `TilingEngine` has the seven-position ladder, fixed halves/quarters,
  `fullSpan` (the ladder's full state on one axis, keeping the other),
  `gridFrames`, `goldenSpiralSlots` (capped at six) and
  `weightedFrames` (squarified treemap, deterministic, gap-inset).
- `WorkspaceStore.layoutGroups` splits a layout command's windows by
  `CGDirectDisplayID`; every preset is then computed in that display's own
  usable area. A window whose display is unknown falls back to the screen it
  overlaps most, not to whichever display happens to be focused.
- `TilingEngine.layout` applies grid, spiral and treemap with per-window
  minimums. The grid widens the column that holds a wide window and drops what
  cannot fit; the spiral reduces its slot count; a treemap that cannot hold
  every minimum falls back to the constrained grid. A window that still cannot
  fit is left in place (a zero frame) and reported, never squeezed.
- A layout command is applied as a set: `LayoutVerdict` waits for every window's
  readback (bounded at two seconds) and reports placed, refused and unconfirmed
  counts plus overlaps, gap erosions and frames outside the display once. A newer
  command supersedes a waiting verdict instead of publishing a stale one.
- `LayoutDriftGuard` watches the accepted frames for eight seconds. Two agreeing
  drifted readings ask for one re-apply; a recurrence within five seconds, or a
  second re-apply, stops the guard. A press, a display transition or a newer
  command clears it, so the user is never fought for a window they moved.
- A display transition is debounced on a fingerprint of the connected displays,
  their usable areas and their scales. The first notification saves every
  group's arrangement under the departing display key; the settle restores the
  snapshot when that key returns. Wake starts a settle even when macOS emits no
  screen-parameter event. Each settle and asynchronous inventory read carries
  the latest transition generation, and the inventory completion rechecks the
  live fingerprint before moving windows. If wake settles on a partial display
  set, MakiDesk leaves windows in place for that pass instead of clamping them
  to the laptop display. Rescue frames from a detached monitor are never
  written back as the arrangement.
- `LayoutAdvisor` classifies windows by app/title (`WindowKind`), reads the
  content measure and chooses grid/spiral/content. `LayoutAdvisor.weights`
  combines the per-kind priors with `0.7 + 0.6 × score/median`. The advisor is
  pure; all of its rules can be read off tests.
- `WorkspaceStore.applyFrame` is the only path that writes a frame, so a layout,
  a drag, a recall and a manual move all remember the same arrangement.
  `FrameMismatch` classifies the readback: rounding is accepted, a size that
  did not move while the position landed gets one size-first retry, and a frame
  the app chose is reported once. `WindowSizeLimitMemory` keeps the floor and
  the fixed length a refusal proved, for the rest of the session. A write is
  size → move → size unless the target is bigger than the source screen or the
  window is off-screen, where it moves first; a window revealed from off-screen
  whose old size would hang off the destination is staged at an origin where it
  fits, then sized, then moved to the target. A hop between backing scales gets
  a longer readback window.
- A geometry notification updates the model only when no command is in flight
  for that window, or when the frame already matches the command's target.
  Animation steps and an app's own answer are left to the verification readback,
  so the model never oscillates on a frame the command did not ask for.
- `ArrowChord` is the two-arrow chord: a Carbon hot key carries one key, so the
  partner arrow's physical state (`CGEventSource.keyState`, no event tap and no
  extra permission) turns an ordinary step into the full span of that axis. The
  pair must still carry its default rows; a remapped or disabled arrow turns the
  chord off. The rule is pure and tested with an injected key state.

`WindowCapture` produces downscaled images on a background queue and
`edgeEnergy` turns them into a scalar. The switcher uses the same captures for
previews, so the advisor does not add a capture pass.

## Window switcher

`WindowPalette` is a SwiftUI panel with a model. Browse mode keeps the keyboard
in the panel (no field focus); `⌥Space` enters search. `PaletteLayoutEngine` is a
pure geometry helper for cards/columns/panel size and has its own tests; in
search mode it also reserves the applications shelf. Previews are cached in
memory, refreshed on open and periodically while the panel is visible.
`ApplicationCatalog` scans `/Applications`, `/System/Applications` and
`~/Applications` off the main thread, coalesces concurrent requests and publishes
value-only `InstalledApplication` records; `ApplicationSearch` ranks them without
I/O. Icons are loaded on the main thread only for the visible matches. The groups
column edits the real groups; ticks are the members of the group being edited.
The footer's layout commands call the same store methods as the menu and
keyboard.

## Persistence

| Data               | Where                                                                                                  |
| ------------------ | ------------------------------------------------------------------------------------------------------ |
| Window groups      | `~/Library/Application Support/MakiDesk/groups.json`                                                   |
| Notes and drafts   | `~/Library/Application Support/MakiDesk/Note/note-<uuid>.txt`                                          |
| Notes session      | `…/Note/session.json` (order, cursors, languages, external paths, tab last-use times, frame, anchor)   |
| Preferences        | `UserDefaults` (theme, layout priors, shelf shake, screenshot folder/view, animations, switcher, etc.) |
| Clipboard history  | Memory only; lost on quit                                                                              |
| Shelf              | Memory + a temporary staging folder; removed on close                                                  |
| Screenshot library | Original image files stay in the selected folder; previews are generated on demand in memory           |
| Peek               | Session only; nothing on disk                                                                          |

Writes are debounced (notes 0.4 s, session 0.6 s) and flushed on hide/quit; the
session carries a clean-close marker. An external file opened as a note keeps a
baseline; saving writes only on `⌘S`.

## Panels and settings

The panels share the app theme: the switcher, notes, clipboard, shelf, HUD,
overlay and Settings all read `PaletteTheme` and repaint on
`.makiDeskThemeChanged`. Settings keeps native controls but paints its
background, sidebar and section cards with the theme, and flips the window
appearance to match light or dark themes. Its window is AppKit's own
(`SettingsController`), not a SwiftUI `Window` scene: SwiftUI builds those with
`.borderless` in the style mask and keeps the title bar behind the hosted
content, which on macOS 26 left the standard close/minimise/zoom buttons drawn
under the content, invisible and unclickable. Its sections are a single enum whose
raw values are the persisted selection, so the menu's deep links and an existing
preference keep pointing at the same page. Pages with many groups split them
into a strip of sub-sections, held as view state: the choice lasts while the
window is open and is deliberately not a stored preference. Animations
have one switch and one duration in Settings; macOS Reduce Motion always wins.
The keyboard reference is a plain data catalogue (`ShortcutCatalog`) rendered by
a searchable window.

`SurfaceStyle.swift` names the app's surface roles — window, chrome, floating
panel, passive card and overlay — and the recipe each one follows: corner
radius, border, and whether the system may supply the fill. `makiSurface`
chooses the native path only for the System theme with Reduce Transparency off;
custom palettes and passive/overlay cards keep the theme fill. Chrome and floating panels use `glassEffect` (Liquid Glass) under the System
theme; the fixed `.bar` and `.regularMaterial` fills remain for Reduce
Transparency and the other themes, so the surface is readable without relying
on translucency.
`PaletteTheme.raisedSurface` mixes a small amount of the theme's text colour
into `surface` for cards: several palettes keep surface and background within a
few RGB steps, and the derived tone gives those cards an edge without leaving
the palette. The blend is capped so the theme's primary text keeps at least its
own contrast floor (4.5:1 where the palette allows it); low-contrast palettes
receive a smaller lift rather than a less readable one. The System theme
returns its semantic surface instead.

`PaletteTheme.selectionSurface` starts from `surfaceSelected` and shifts it
toward the theme accent, so a selected tab or bar control cannot disappear into
a raised card tone (SynthWave 84 needed this). The shift is stepped back until
the theme's text keeps its contrast; when the palette cannot spare any, the
accent border and the selected row's second cue carry the state.

`Typography.swift` holds the small fixed type scale the panels share: `micro`,
`meta`, `body`, `content`, `title`, `reading`, `section` and `caption`, with the
weights the chrome needs. Surfaces whose text scales with their own metrics — the
switcher cards, HUD and note editor — keep deriving their sizes locally; the
scale covers panel headers, list rows, hints and Settings copy.

`MicroInteractions.swift` holds the hover wash and hover border for flat
actions, keycaps and picker rows, plus the press style used by footer buttons.
The wash never changes a control's measured size, and Reduce Motion removes the
fade while keeping the state.

`ThemedTextCursor` keeps the caret and the selection on the theme accent for
every editable control. They all edit through AppKit's shared field editor, an
`NSTextView` that posts `NSText.didBeginEditingNotification`, so one observer
covers SwiftUI text fields, search fields and the Notes editor without owning
any of them; a theme change repaints the open ones immediately.

Opening an application is part of the search palette (R12), not a panel of its
own: the shelf under the field lists the installed applications. Ranking lives
in `ApplicationSearch.launcherResults` — name, then executable, then bundle id,
with recent use only ordering an empty field and breaking ties — and
`ApplicationUsageStore` keeps that history in one bounded JSON table in the
defaults, read when the palette opens and never polled. `ApplicationCatalog`
owns the coalesced scan and the `⌘Return` new-instance launch, which the palette
asks for instead of duplicating.

`CommandCatalog` (T38) is the typed form of the menu: phrases, a one-line
summary and the action each one runs, all values. `CommandBoxController` shows
them in a panel with an `NSTextField` that reports the arrows, Tab, Return and
Escape through `doCommandBy:`, so the palette's keys work while the field has the
keyboard. Running a command goes through the same `applyShortcut` the menu uses,
so a phrase and a menu row cannot diverge.

The utility bar (F1/F2) is a `FloatingPanel` in the `passive` style at
`.statusBar` level, placed at the top of the display's `visibleFrame` so it never
sits behind the menu bar and never reserves space. `BarReveal` is the whole
decision — a 250 ms dwell in the trigger band, a 400 ms linger, a dismissal that
waits for the pointer to leave, and a pin that suppresses the retreat and makes
an outside click leave the bar alone — as
a value with the pointer and clock injected, so the timing is tested without a
panel. The band is the whole menu bar where the display has one
(`frame.maxY - visibleFrame.maxY`), with a 12 pt minimum at the top edge
elsewhere; while the bar is open it counts as part of the bar, so the pointer
can rest at the top and move down in its own time. A screen change repositions a
pinned bar instead of closing it. `UtilityBarController` samples the pointer at
10 Hz through one
`RunLoop.common` timer that exists only while the setting is on, and stops it,
the click monitors and the `NSWorkspace` observers when it is turned off.
`BarItemCatalog` is the only list of controls: command entries name an existing
`ShortcutAction`, one app launcher without a keyboard shortcut opens BLE, and
option entries call the setting owner directly, so the bar never grows a
second implementation of either behavior. `BarConfiguration`
(`Application Support/MakiDesk/utility-bar.json`) holds
the presentation the catalog does not: visibility, order inside each zone and an
optional title and symbol per button. It is the only hand-editable bar state,
loaded at start and re-read with one `stat` when the bar appears, so an edit
applies without a relaunch; a corrupt file is quarantined as `.bak` and a newer
one is used read-only. Ids missing from the file are appended visible, so a new
catalog button needs no migration; the old comma-separated hidden list is read
once and then removed. The right-hand controls never leave the bar.
`UtilityBarView` uses three rows with named groups for panels, apps, capture and
tools, quick toggles, and system status. The height range is 156–220 pt, keeping
the larger controls readable in every row. Each row gets an independent width
plan, and the unplaced controls share the More menu. `BarLayout` picks
what fits from the widths the view also uses, badges included (least important
first, rightmost on a tie), and the remainder becomes an `NSMenu` anchored under
the chevron rather than at the pointer, because a passive panel must not become
key and a keyboard session can open it from another display. Mouse and keyboard
activation both call the same overflow presentation path. The Timer button
carries the nearest countdown as
its badge; a second info control with the same name was removed. `⌃⌥B` is the one
keyboard session: the panel's `canBecomeKey` is true only then, arrows move the
selection, Esc closes, and `PanelFocusReturn` gives the keyboard back. Its
window number is passed to `SCContentFilter(display:excludingWindows:)` while it
is visible, so the bar stays out of screenshots, OCR and recordings.

### The terminal helper (F1)

The terminal is a second app, not a panel. `MakiDeskTerminal.app` lives in
`Contents/Applications/` with bundle id `com.makidesk.app.terminal`; it is
`.regular` while its main window is open and is signed before the outer app. It links
GhosttyKit (a static xcframework, MIT) and lives in the separate `Terminal/`
SwiftPM package, so `swift build` at the repository root neither needs the
binary nor rebuilds the helper. `MakiShared` is the only code both apps link: the
message envelope, length-prefixed framing and the socket location. The workspace
model and its persistence live in `MakiTerminalCore`, which is free of AppKit.
Ghostty config reloads keep the previous config alive through app and live-surface
updates, then free it; shutdown frees the app and current config after detaching
all surfaces. Helper socket writes have a one-second send timeout; a MakiDesk peer
that stops reading is disconnected instead of blocking the IPC queue or quit.
Terminal build tasks prepare the pinned xcframework through
`scripts/fetch-ghosttykit.sh`: static-library filenames and matching plist
paths are normalized to the `lib` prefix required by Xcode 26 SwiftPM.
Existing local engines are prepared in place, not replaced or recompiled.
`⌘W` closes the focused pane; with one pane it closes the workspace, and with
one workspace it hides the window. `TerminalProcessTree` compares the foreground process id with the pane's shell
(the process below `login`, or the helper's direct child): a deeper process is
a running command. Parent lookups use `sysctl(KERN_PROC_PID)` because
`proc_pidinfo` refuses the setuid `login` wrapper. `ghostty_surface_needs_confirm_quit` is the fallback when the
tree cannot be read, and a configured SSH/tmux session always counts; either
case shows a Cancel-default confirmation before the pane or workspace is
removed; cancelling puts the keyboard back in the pane. The generated config no longer sets `confirm-close-surface = false`, so
the fallback is not suppressed.

Closing the main window orders it out and switches the helper to `.accessory`:
the surfaces stay alive, MakiDesk's ⌃⌥O calls `showMain` (which restores
`.regular`), and `applicationShouldTerminateAfterLastWindowClosed` is false.
Only Quit ends the shells, and `applicationShouldTerminate` shows a warning with
Cancel as the default button first.

MakiDesk talks to it over `~/Library/Application Support/MakiDesk/Terminal/terminal.sock`
(`0600`, directory `0700`). Frames are four big-endian length bytes plus JSON;
the kinds are a closed set (`hello`, `welcome`, `showMain`, `hideMain`,
`toggleQuake`, `ping`, `quit` and events, including `attention` for a shell
notification that becomes a MakiDesk notice and `openSettings`, which the
helper's MakiDesk menu uses to show Settings ▸ Terminal). The helper accepts one client, checks
the peer pid and that it is MakiDesk (bundle id, or the development binary by
name), and replies to `hello` with its version and pid. `TerminalClient` keeps
the connection, retries a launch up to 30 times at 150 ms intervals, and reports
failure in a notice; none of it blocks the main thread. A development `swift run`
looks for `dist/MakiDeskTerminal.app`, because it has no app bundle to nest into.
The envelope `version` is authoritative for every message: a missing value
defaults to legacy v1, while unsupported versions are rejected on encode and
decode. The optional handshake `protocolVersion` is a compatibility echo and
must match when present; app and build versions are informational. JSON
fixtures in `TerminalWireTests` freeze representative v1 hello, welcome, state
and command messages; incompatible v1 shape changes require a new wire version.
The helper binds its socket at the start of application launch, before Ghostty
initialization and workspace restoration, so the handshake is not delayed by
creating the first set of terminal surfaces.
The Git scroll document is installed in its clip view before constraints between
them are activated. Constraint priorities are configured before activation;
violating either ordering can interrupt window construction with an AppKit exception.

Inside the helper, a workspace is one sidebar row and one binary split tree of
terminal panes; surfaces are reused across rebuilds, so switching workspaces
never restarts a shell. Keyboard pane focus (`⌘⌥` arrows) reads each visible
pane's frame from the live view hierarchy and asks
`TerminalPaneNavigation.neighbor` in `MakiTerminalCore` for the closest centre
in that direction, so unequal splits and divider positions are respected without
walking the tree. Zoom is a `zoomedPane` on the workspace: the rebuild shows
that one pane, splitting clears it, and closing the zoomed pane clears it too;
`equalizeSplits` rewrites every ratio to 0.5 in the tree. A pane may carry a command instead of the login shell:
an SSH profile in `settings.json` or the tmux preset becomes one, the sidebar's
`+` menu starts a workspace with it, and the layout remembers it. Every pane
receives `MAKIDESK_TERMINAL=1` and its workspace id through Ghostty's env-vars
field, so scripts can identify where they run. Workspace order, titles, split
ratios, the selection, the zoomed pane, each pane's last directory and its
command are written to
`Terminal/workspaces.json`, atomically and
with the usual quarantine/version rules; newer-format layout and window-state
files remain read-only, and persistence errors are surfaced in the helper.
When tmux is available, every pane command is wrapped in a stable per-pane
`new-session -A` command, including default shells and configured SSH/Docker
commands. Legacy saved pane commands are wrapped during restore and persisted;
already-managed tmux commands keep their session name. New MakiDesk sessions
use a dedicated `makidesk-terminal` socket and `/dev/null` config, while
explicitly attached sessions and older saved commands remain on the default
socket. Closing a pane or workspace detaches its client; the + menu has a
separate confirmed action to end the focused managed session. Helper
termination frees Ghostty surfaces but leaves tmux sessions available for
reattach. Restored dedicated commands use `attach-session` and do not replay
their original startup command when the session is missing. At startup, a
worker lists per-pane sessions on both sockets and recovers any pane id not
present in the saved layout, covering a crash before the debounced layout
write. The session environment carries the workspace id so agent hooks retain
their destination during that recovery. Each pane also stores a typed socket,
target and session reference in the version 2 layout. New managed sessions
carry a random reference UUID in their tmux environment; the restore command
checks it before attaching and refuses to create a replacement session.
The workspace list marks tmux-backed panes separately. Startup enumerates the
default tmux server after recovering managed pane sessions, compares session
names with the workspace commands, and offers unassociated sessions as new
workspaces. The + menu can enumerate unassociated sessions and attach one,
including a session already attached elsewhere, without wrapping it in a
second managed session. External session references include tmux session ID,
creation time, server PID and start time. Reconnect compares that snapshot in
the same server command that attaches; if the identity is missing or changed,
the pane falls back to a shell with a prompt to select the session again. A
separate **MakiDesk tmux Sessions** menu enumerates
the dedicated server with attached-client counts. Reconnect and termination
commands carry the per-session UUID; detaching removes only the matching
MakiDesk pane client and preserves the session for other clients.
Terminal settings set tmux's global `status` option only on the dedicated
MakiDesk server and apply the chosen value to its sessions, including existing
session-local overrides. Explicitly attached sessions on the default server
keep their existing options. Managed termination checks the session UUID and
runs the conditional kill in one tmux server command. Layout decoding drops
typed tmux references whose pane IDs are no longer in the split tree. The
managed server also disables `exit-unattached` and `destroy-unattached`; its `/dev/null` config prevents
personal tmux startup files from changing that policy. Managed session history
is capped at 10,000 lines per pane. Future sessions inherit the respective
server defaults; clients attached to an affected session see the same line.
tmux commands run through a bounded process
runner; session enumeration returns errors separately from an empty list, and
status-bar retries are timed and revision-checked. The optional Git sidebar runs `git rev-parse` and porcelain
status for the focused pane's working directory on a worker queue; it renders an expandable path tree and
shows an explanatory empty state when the directory is outside a repository. While visible it refreshes
every five seconds and stops its timer when the window is hidden. Collapsing the
sidebar removes its content constraints and attaches the pane container to the
content view's trailing edge without rebuilding terminal surfaces. A separate
constraint-backed divider resizes the Git sidebar; the workspace sidebar keeps
its own draggable divider. Both widths are saved with the main window frame in
`Terminal/window.json` and restored when the helper reopens, along with whether
the Git sidebar was open.
Without tmux, the original command runs directly and only layout state can be
restored.
Debounced layout and frame writes run on a serial worker queue; confirmed Quit
flushes the latest snapshot before surfaces are detached. Scrollback is not persisted. Closing the
last pane of the last workspace starts a fresh shell instead of leaving an empty
window. The main window's frame is saved (debounced) to
`Terminal/window.json` and restored only when at least a title-bar-sized part of
it still meets a `visibleFrame`; an unplugged display therefore yields a
centered window. The state also stores the workspace and Git sidebar widths.
It preserves the Git sidebar's open/closed choice as well.
The helper's surface callbacks forward title, cwd and close
events to the window controller; the focused surface answers clipboard requests.

`⌃⌥O` and the menu bar item call `TerminalController`, which sends `showMain` or
launches the helper; `⌃⌥Q` sends `toggleQuake`. The quake is a borderless
`NSPanel` at the floating level with its own scratch workspace, kept alive while
hidden and deliberately outside the saved layout. On each show it takes the
visible frame of the display under the pointer (falling back to the helper's
screen, then the main one) and is placed by the pure
`TerminalQuakePlacement.frame`, so negative display origins and a short
`visibleFrame` stay correct. It carries the Accessibility
identifier `com.makidesk.terminal.quake`; `WindowController`'s discovery drops a
helper window that reports it, so the quake never becomes a card in the switcher
or a tiling target while the helper's main window stays a normal window.

Search lives in the engine too: the find bar (`⌘F`, one per window) sends
Ghostty `search:<needle>` and `navigate_search:next|previous` binding actions,
and the `startSearch`/`endSearch`/`searchTotal`/`searchSelected` surface actions
feed its count. The bar is an AppKit overlay inside the pane host, so it follows
splits and the quake panel; the formatting and clamping of that state are a pure
`TerminalSearchState` in `MakiTerminalCore`. A search session ends when the
workspace is rebuilt, its pane closes or the bar is dismissed.

An image paste cannot reach the shell as a picture: when the clipboard has an
image and no text, `⌘V` writes a PNG under `Terminal/pasted-images/` on a
worker, then types its shell-quoted path at the cursor. `TerminalImagePaste`
owns the name, the quoting and the retention rule (newest 100, at most a week);
the helper prunes at launch and after each paste, and a paste whose encode
finishes after the keyboard moved to another surface is dropped. Text paste
still goes through Ghostty's `paste_from_clipboard`.

The pane is also an accessibility text area. `TerminalSurfaceView` answers
`AXValue` with the active screen read through `ghostty_surface_read_text`, and
`TerminalAccessibilityText` in `MakiTerminalCore` caches that snapshot for half
a second and remembers recently vended values. A client that writes back the
screen it read plus its phrase therefore types only the phrase; a value that is
not an edit is taken literally. A line break inside the text takes
`ghostty_surface_text` (the paste path), while a trailing newline becomes a
Return key press. Selected text and its range come from
`ghostty_surface_read_selection`; after an insertion the helper invalidates the
snapshot and posts `valueChanged`. None of this reads or stores text beyond the
screen snapshot in memory.

Rendering follows what is actually on screen. `TerminalSurfaceView.setRendererVisible`
forwards to `ghostty_surface_set_occlusion` — the C flag is **visible**, so
`false` pauses the renderer — and the window controller recomputes it after a
workspace switch, when the quake opens or closes and on
`windowDidChangeOcclusionState` plus key/main transitions. Panes of unselected
workspaces, a hidden quake, a minimized window and a hidden app stop drawing
while the shells and their output processing continue.
`TerminalRendererVisibility` in `MakiTerminalCore` holds the rule: an occlusion
verdict is honoured only after the window has reported `.visible` once, a key
window is always visible, and before that first report the ordinary on-screen
state is trusted (virtual displays may never raise the bit). A surface created
while the pane is off screen replays the flag on creation.

Ghostty's `MOUSE_SHAPE` and `MOUSE_VISIBILITY` actions are forwarded to the
pane too: `resetCursorRects` uses the shape Ghostty asks for (an I-beam over the grid, a
hand over a URL while ⌘ is held), and hiding the pointer uses
`NSCursor.setHiddenUntilMouseMoves(true)` from the typing path, so the setting
clears on the next movement rather than leaving a hidden cursor behind.

A terminal bell still beeps, and `GhosttyRuntime.onBell` gives the controller
the ringing surface: `markAttention` adds the workspace dot when that workspace
is not the one in front. It shares the dot and its clearing rule with shell
notifications and a failed or long command.

The helper also ships `Contents/Resources/bin/makidesk`, a one-shot client for
the same socket. `status working|waiting|done [--title …]` reads
`MAKIDESK_WORKSPACE_ID`, sends one `agentStatus` frame and exits; the server
accepts it by executable name and only updates a sidebar dot. `hook` is the same
message in a form that can never fail the caller — no pane, no helper or a
malformed environment all end with exit code 0 and no output, because an agent
hook must not block a prompt and `UserPromptSubmit` stdout would join the
model's context. `hooks status|install|uninstall` manages the opt-in Claude Code
hooks described below. Panes receive `MAKIDESK_CLI` with the stable link's path.

`AgentHooks` in `MakiShared` owns the installation for **Claude Code** and
**Codex**: it parses the agent's settings file as a JSON object
(`~/.claude/settings.json` or `~/.codex/hooks.json`), leaves every key it does
not own alone, and identifies its own handlers by the `hook` marker in their
`args`, so a moved app can replace stale paths and removal never takes a user's
handler with it. Claude Code maps `UserPromptSubmit` → `working`, a
`Notification` matcher (`permission_prompt`, the elicitation dialogs,
`agent_needs_input`) → `waiting`, and `Stop`, `StopFailure` and `SessionEnd` →
`done`. Codex has no notification event, so `PermissionRequest` is `waiting`,
`PreModelRequest` returns to `working` once the approval is answered, and
`Interrupt` joins `Stop` and `SessionEnd` as `done`; its `SessionEnd` ceiling
makes the handler timeout three seconds instead of five. Each is an exec-form
command with the stable CLI path. The first install copies the original file to
`<name>.makidesk-backup`; a file that is not valid JSON or whose `hooks` value
is not an object is refused and left untouched. Codex reviews non-managed hooks
before their first run, so its rows say to trust them with `/hooks`. Settings ▸
Terminal ▸ Agents gives each agent a row that reads that state off the main
thread and performs the merge on a background task.

Agent state remains workspace-scoped and volatile. A transition to `waiting`
is relayed back through the local socket as an attention notice; terminal
notices include workspace and pane ids so their HUD action can select and focus
the originating target. The helper sidebar also renders the selected
workspace's current agent state below its workspace list.

The sidebar's AI account card is global to the helper, not attached to a
workspace. `CodexAccountUsageReader` starts one owned `codex app-server
--stdio` child on demand, negotiates `initialize`/`initialized`, and requests
only `account/rateLimits/read` and `account/usage/read` from the [documented
app-server protocol](https://learn.chatgpt.com/docs/app-server). It declines unsupported
server-initiated methods, never starts a thread or turn, caps response data,
times out and terminates only its own process. `CodexAccountUsageParser` in
`MakiTerminalCore` accepts only the documented quota windows, reset count and
account-wide token summary. The helper retains the last snapshot in memory;
refresh begins on visibility and repeats every five minutes only while the main
window is visible. Hiding the window cancels the timer and active request, and
generation checks discard late responses. `GitHubCopilotUsageReader` uses the
locally authenticated `gh` CLI for the current user's billing identity and
current-month Copilot premium-request and AI-credit reports. It does not read
or store GitHub credentials. Each CLI process has a timeout and output bound;
refreshes coalesce, stop when the window hides, and publish only for the current
generation. `CopilotAccountUsageParser` retains only aggregate counts in helper
memory; organization-managed billing requires organization access and is outside
this user-level reader.

`TerminalController`, `DockerController` and `BrowserActivationObserver` watch
`NSWorkspace.didActivateApplicationNotification`. While any helper is
frontmost, they call `ShortcutManager.setSuspended(_:keeping:)`: panel and
second-level rows and the peek hold key are unregistered so the helper receives
those combinations. The helper-open rows and, when the existing preference is
enabled, MakiDesk's window-arrangement rows stay registered. Losing focus puts
the full table back. The peek's press and release handlers outlive their Carbon
registration, so a refused hold key is retried at the next change.

Settings and theme travel as two JSON documents in
`Terminal/settings.json` and `Terminal/theme.json`, written by MakiDesk and read
by the helper. `TerminalController` owns the settings in memory for the
Settings ▸ Terminal page, writes them on every edit and tells the helper
`settingsChanged` through the socket after a short debounce; a theme change
regenerates `theme.json` from `PaletteTheme` and sends `themeChanged`. The helper
reloads both with `ghostty_app_update_config`, so an open terminal picks up the
font, cursor, selection copy, pointer hiding and colours without a restart; the
shell command and the scrollback limit apply to new panes. The generated configuration also disables
Ghostty's shell-integration cursor (`shell-integration-features = no-cursor`),
so the chosen shape is not replaced by a bar at the prompt. Each theme carries
its own sixteen ANSI colours and the surface/text/accent colours for the
helper's sidebar and title bar.
`PaletteTheme.all` also supplies the GitHub Light/Dark, Everforest Dark and
Monokai palettes. Their IDs are the persisted theme values and each has a
matching terminal ANSI palette, so the helper continues to follow the selected
theme without a separate preference or migration.

### The Docker helper (F4)

Docker is a second helper app, `MakiDeskDocker.app`, nested in
`Contents/Applications/` with bundle id `com.makidesk.app.docker`. It is
`.regular` while its window is open and `.accessory` when hidden. It lives in
the separate `Docker/` SwiftPM package: `MakiDockerCore` owns the models,
parsing, Compose grouping, command builders, prune plan and log buffer, while
`MakiDeskDocker` owns AppKit/SwiftUI. The core is Foundation-only apart from the
shared exec validation, so the parsers and the prune policy are unit-tested
without a daemon. The root package does not build the helper.
The resource tables retain SwiftUI sorting and selection; an AppKit header view
draws their column labels and sort indicator using the current theme and is
restored when its SwiftUI owner is dismantled. Container group headers retain
native sections and use a non-interactive AppKit background to cover the full
native group row, including its margins.
Layout tokens (radii matching `MakiRadius`, a spacing scale, the 13 pt content
size) and the dark/light test of a theme document come from `MakiShared`
(`MakiDesign`); status colours (running, paused, healthy, connection) come from
`DockerUITheme`, and small views read the theme through the `dockerTheme`
environment value.

The data path is deliberately CLI-first. `DockerCLI` runs `docker` with
`Process`, passing arguments as an array (never a shell string), forwarding
`--context`, reading both pipes on a worker, and enforcing a timeout with a
TERM-then-KILL escalation. The runner waits for the process exit before the
pipes (a 2 s grace), so a credential helper or plugin that inherits them cannot
block it past the timeout. PATH is extended with the docker folder and the usual
tool folders so `docker-credential-*` helpers are found in a GUI launch. User
operands follow `--`; stderr in errors keeps only its last lines. Actions are
tracked in one cancellable task that quitting also cancels, `connect()` carries
a generation, and streamed logs go through an incremental UTF-8 decoder. `DockerReader` turns the JSON into values: `docker ps
-a --no-trunc --size --format` with isolated `.Label` fields for the Compose
project, `docker images`, `docker volume ls`, `docker network ls` plus one
`network inspect`, and `docker system df -v --format '{{json .}}'`. Labels are
never parsed from the comma-separated `Labels` string. Actions are the normal
CLI verbs (`start`, `stop --time 10`, `restart`, `pause`, `unpause`, `kill`,
`rm`, `compose ...`) with the project directory and every `-f` file taken from
the container labels. A missing file disables the group action instead of
inventing a project.

MakiDesk talks to the helper over
`~/Library/Application Support/MakiDesk/Docker/docker-control.sock` (`0600` in a
`0700` directory), with the same four-byte length prefix plus JSON as the
terminal and a closed `DockerMessage` set. `DockerClient` launches the helper on
demand, keeps one connection, retries the handshake, and reports failures in a
notice. The helper accepts one client and checks the peer bundle id. MakiDesk
sends `showMain`, `hideMain`, `themeChanged` and `quit`; the helper sends
`openExec` when the user asks for a container terminal. `openExec` carries only
a validated container reference and an allow-listed shell, never a command line.
MakiDesk relays it to `TerminalController`, which sends the typed `dockerExec`
kind to the terminal helper; `TerminalWindowController.openDockerExec` composes
`docker exec -it <id> <shell>` with `DockerExecValidation.command` and creates a
workspace whose command is persisted like an SSH profile. This keeps the
terminal's one-client invariant: the Docker helper never connects to the
terminal socket.

`DockerStore` is the main-actor view model. Reads are sequential and publish each
list as it arrives, so the first paint does not wait for disk usage; a generation
check discards a superseded result, and the refresh task exists only while the
window is visible and the app is active. `DockerRefreshCoalescer` retains at
most one manual, automatic or post-action refresh requested during an active
read. A
successful complete read updates `lastUpdated`; a later partial failure keeps
that timestamp so the UI can mark retained inventory as potentially stale.
`DockerAttention` derives unhealthy, restarting, dead and unknown-state items
from the current inventory without maintaining a second state store; stale
unhealthy health values are suppressed when every member of that Compose group
is stopped. One `DockerInspectModel` per selected container loads once at the
detail-pane level and shares its generation-checked result between Overview and
Inspect, so switching tabs does not clear or duplicate the request. Logs are
a separate `DockerLogStream` process with a bounded `DockerLogBuffer`; the log
viewer incrementally parses ANSI SGR colors and bold styling while retaining
the raw buffer for filtering and copying. Stats
poll only while their tab is visible and retain the last sample with a stale
indicator on a transient miss. The Processes tab uses Docker's top command at
a slow interval only while visible, and `DockerProcessParsing` preserves the
command tail when splitting fixed columns. `DockerRegistryPage` derives
best-effort web pages for Docker Hub, GHCR, Quay and other named registries; it
only hands the URL to the default browser after an explicit click. Resource
search state is held independently for containers, images,
volumes and networks, and each section owns the placement of its search field;
Cleanup has no search control. Prune uses `docker system prune` for the basic action and
`docker system prune --all --volumes` for "prune all", with the preview computed
from the inventory because Docker has no dry-run. The helper writes
`Docker/window.json` and `Docker/settings.json`; MakiDesk writes
`Docker/theme.json`. `DockerController` watches activation to suspend MakiDesk's non-window
shortcuts while the helper is frontmost, mirroring the terminal. Its standard
Window menu lists the open Docker window. `Taskfile` builds and bundles it with `docker:build`,
`docker:bundle`, `docker:release` and `docker:run`; `bundle` copies it beside the
terminal helper and `sign` signs the Docker helper before the outer app.

### The browser (F5)

The browser is a third helper app, `MakiDeskBrowser.app`, nested in
`Contents/Applications/` with bundle id `com.makidesk.app.browser`. It is a
regular app with its own Dock/⌘Tab identity, so its window is discovered by the
same AX inventory as any other app and can be tiled, grouped and recalled
without a special path. It lives in the separate `Browser/` SwiftPM package:
`MakiBrowser` owns the model and UI, `MakiDeskBrowser` is the executable. The
root package does not build it; `task browser:bundle` does.
The standard Window menu lists open browser windows. The MakiDesk palette is
searchable by both the browser app name and each window title; the helper-open
shortcut and optional window-arrangement shortcuts remain available while the
browser is frontmost.

`BrowserStore` is the main-actor model and the only owner of the live WebKit
objects. The value array `tabs` is observable and persisted; `BrowserTabSession`
holds one `WKWebView`, forwards navigation and failure callbacks, and observes
URL, title, loading and back/forward state with a coalesced main-thread KVO
update. Publications verify that the session still belongs to the tab. Site
changes refresh the row's title, favicon and blocker exception; same-document
URL/title changes such as SPA routes update the row and address state. A tab is
created lazily when selected, and a session is stopped when
the tab closes or the app quits. `BrowserTabLifecycle` is pure: pinned tabs
never expire and `BrowserStore.close(_:)` refuses to remove them, a tab younger
than 24 hours is Active, from 24 to 48 hours it is Old, and at 48 hours it is
closed; `BrowserTabLifecycle.ordered` is the MRU sort
used by the sidebar and `⌘1…9`. One `Timer` with a five-minute interval and a
60-second tolerance drives the labels and the transitions; there is no timer per
row, and wake/clock changes force a recalculation. The icon rail offers a
confirmed `closeAllOldTabs` action, which uses the same protected close path.
Page interaction updates
`lastUsed` through a local event monitor, throttled to once a minute.

`⌘R` calls `WKWebView.reload()`; `⌘⌥R` and the reload button's context menu
call `reloadFromOrigin()` to bypass the local cache. Navigation failures are
classified into offline, missing server, unresponsive server, certificate,
secure-connection and generic cases. The transient failure is keyed by tab and
covers the mounted WebKit view with a recovery screen; it is cleared when a new
navigation starts or succeeds. Recovery commands clear the overlay state and
act on that still-mounted view. `BrowserTabSession` tracks the current
`WKNavigation` identity and `BrowserStore` checks that the session is still
current before publishing a failure, so an older request cannot cover a newer
page.

The left column is an icon rail plus a resizable tab column in an `HSplitView`;
the rail holds navigation, address, copy URL, external-browser chooser,
download-manager presentation, new tab, pin, summary, blocker, compact-mode
and settings. The external-browser chooser reuses the incoming-link app
selection and passes the current URL to the chosen HTTP/HTTPS handler.
The address overlay is a SwiftUI view shown only on `⌘L` or on the link icon; it
takes the keyboard, returns it to the web view on Esc, and never reserves layout
space above the web view. Up/down move through local history suggestions and
Return opens the highlighted one. Compact mode shrinks the tab column to
favicons only. A new tab selects itself, shows an empty web view and
prefills the configured default page. Browser `⌘` commands are handled by a
local key monitor in `BrowserWindowController`, not by the global Carbon table.

`BrowserAdBlocker` compiles a content-rule list from the starter domain array
and attaches it before the web view is created. The per-domain exception lives
in `browser-settings.json`; a tab can override it for the session. The store
adds or removes the compiled rule on the existing session's
`WKUserContentController`; explicit blocker toggles reload the current page so
the new policy takes effect, while a cross-domain commit updates the rule for
subsequent page loads without replacing the session. The starter list is a real
network blocker, not a full EasyList/uBO replacement; the production conversion
pipeline is described in the browser analysis.
The WebKit representable is keyed by session identity rather than tab identity,
so SwiftUI attaches the replacement view after a rebuild instead of retaining
the removed view for the same tab.

The helper registers for HTTP and HTTPS URL events in its bundle metadata.
`BrowserAppDelegate` passes incoming links to `BrowserAppController`, which
queues them in `BrowserStore` until the user chooses MakiDesk Browser, an
installed URL handler, or cancellation. The MakiDesk Browser choice uses its
48 pt app icon, matching the other chooser entries. The settings action requests default
HTTP and HTTPS handlers through `NSWorkspace`; system consent remains under
macOS control. The link is opened in a new tab only after the user chooses
MakiDesk Browser. External handlers are displayed in a three-column icon grid,
ordered by their last successful selection with alphabetical fallback. The
bounded usage map stores bundle identifiers (or app paths when unavailable)
and timestamps in browser settings; it does not store the associated URLs.

`BrowserWindowController` restores the saved AppKit frame and keeps a small
placement record with the display identity. Move and resize events are
debounced; closing the window flushes the latest frame. If the saved display
is disconnected, the same size is centered on an available screen.

The browser chrome follows MakiDesk's selected palette. MakiDesk writes a
`browser-theme.json` document and posts a distributed notification at startup
and on palette changes; `BrowserStore` owns the notification observer, reloads
the document off the main thread with at most one pending reload, and updates
the window appearance and SwiftUI surfaces. The System palette leaves appearance
to macOS. This affects browser chrome only, not web page styles.

`BrowserFaviconProvider` fetches the site's icon in an ephemeral `URLSession`,
decodes it off the main thread and extracts a dominant colour; a missing icon
falls back to a stable hash of the registrable domain. `BrowserSummaryController`
extracts visible page text in WebKit's isolated client world and streams a
summary using the provider selected in browser settings. Apple Intelligence
runs via Foundation Models; Ollama uses its streaming `/api/chat` endpoint on
the loopback host with the configured model (default `qwen3.5:4b`). Both prompts
request Markdown in the configured language (system language by default) and
within the configured maximum length (100–1000 words, default 200). The panel renders streamed Markdown headings, lists,
quotes and inline formatting. The
controller cancels generation on navigation or tab close. Ollama receives the
extracted page title, URL, and text; neither provider's page text is logged by
MakiDesk. A separate rail
button opens the official ChatGPT app with the current URL and an Italian
prompt prefilled; the user reviews and sends it there. This handoff does not
extract or transmit page text. `BrowserHistoryStore` keeps a bounded local list
of visited addresses. The omnibox combines those local matches with open tabs
and a direct-visit option; search suggestions are local actions that navigate
only after selection, so partial queries are not sent to a provider while typing.

Navigation failures replace the WebKit view with a typed recovery screen.
WebKit's cancelled-navigation error is ignored so the Stop action does not look
like a failure.

`BrowserTabSession` converts a navigation action with an HTML download
attribute, or a response WebKit cannot display, into `WKDownload`. It retains
active download objects and acts as their delegate. Each download presents an
automatic destination in `~/Downloads`, creating that folder if needed and
reserving a collision-free filename. A bounded main-run-loop timer publishes
download progress to the main-actor `BrowserStore`; the session-only manager
can reveal or open completed files and clear completed entries without deleting
the files. Active entries can cancel their `WKDownload`; cancellation removes
the session's progress tracking and prevents a pending destination callback
from starting the transfer. Download navigation failures are suppressed for the converted
download so a file response does not replace the current page with an error
screen. Closing a tab cancels its active downloads; closing the browser ends
the in-memory download list.

`BrowserTabSession` presents upload, JavaScript and HTTP authentication sheets
through the injectable `BrowserDialogPresenter`. Pending WebKit callbacks are
single-shot and receive cancellation values when the session stops. HTTP Basic
and Digest credentials use WebKit's session-only credential persistence. A
pure navigation decision maps link gestures to background tabs, blocks `file:`
URLs and asks before handing external schemes to `NSWorkspace`. Popup windows
without a direct link gesture are blocked with a short notice; gesture popups
retain the URL-only new-tab behavior.

Tabs, pin state, last use, favicon colour, blocker exceptions and the address
history are written atomically to `browser-tabs.json`, `browser-settings.json`
and `browser-history.json` with a two-second debounce for the tab list; expired
tabs are dropped on load. The writes run on a serial background queue in the order
they were made, so navigation never waits for the disk; quitting waits for the
pending tab save before the process exits. There is no browsing-history screen and no page-content
cache on disk. MakiDesk launches the helper through `BrowserLauncher`; `task
bundle` embeds it and `task reload` kills it before rebuilding.

Private tab identity is session-only: each private tab retains its own
nonpersistent WebKit data store across session recreation. It is released when
the tab closes or expires; private tabs are filtered from tab snapshots and
history writes. The opt-in `webInspectorEnabled` setting supplies the
default for `WKWebView.isInspectable`; a session-only per-tab override powers
the icon-rail toggle. Reader mode and summaries share a bounded page-text
extractor that scores semantic/article containers, penalizes link-heavy blocks,
and skips common navigation, promotion, comment and share elements. It keeps
the resulting text in memory;
its generation token prevents an extraction from publishing after navigation,
tab selection or closure. Site-data clearing fetches WebKit records from the
current tab's data store, removes host-related records after confirmation, and
reloads same-domain sessions in that store.


`ScreenshotCaptureWatcher` (T48) keeps one FSEvents stream on the screenshot
folder while the opt-in notice is on, baselines the files already there, and
announces only a fresh image, with Shelf and Copy text as actions. Its policy —
enabled, not while secure input is on, image, younger than eight seconds — is a
pure rule with tests; the scan runs on a worker and publishes on the main actor,
and the library and the watcher share the localised capture names
(`ScreenshotNames`) so they cannot drift.

`ScreenshotAnnotationController` (T40) takes one picture — an area through the
shared selector, the window in front of the app that was in front before our
menu opened, or the display under the pointer — and shows it in one editor.
Marks are values in normalised coordinates rendered into pixels by
`MarkupRenderer`, so the preview and the saved file cannot disagree; a crop is
the one operation that changes the capture itself, and `MarkupCrop` moves the
marks into the new space so they stay where they were drawn.

`ScreenRecordingController` (T40) records an area with `SCStream` into an
`AVAssetWriter` (H.264, 30 fps, system audio when the setting is on). The stream
hands its samples to one serial queue and pause/resume/stop are commands on that
same queue, which is the documented invariant behind `@unchecked Sendable` on
the session; a paused stretch is cut out by retiming the samples instead of
leaving a frozen frame. The writer opens the file itself, so a session that
never saw a frame removes it again and reports "nothing captured" instead of
leaving an empty movie. The menu-bar menu owns pause/resume/stop while a
recording runs, and its icon changes so the recording is not forgotten.

`NotesEditorView` (T20) adopts the system's Writing Tools (T64) instead of
writing prompts: the text view asks for a plain-text result, the delegate hands
the system the fenced code blocks of the note (`NotesWritingTools`, a pure scan
with tests) so an example is never rewritten, and the session's begin/end
suspends the syntax highlighter (`NotesHighlighter.setSuspended`) and the
automatic draft write, which then runs once for the whole rewrite.

`NotesStore` restores metadata first on both the app's asynchronous path and the
synchronous action path (new note, open by id, external drop), and loads a body
on demand; until the selected body is ready, the editor and its status stay
blank. New notes default to Markdown, while opened files infer syntax from their
extension. The synchronous restore reads titles and the session only, never every
body. MakiDesk launches the regular `MakiDeskNotes` helper with `⌃⌥N`; a bounded
file queue under `Application Support/MakiDesk/notes-requests` carries show,
insert and add-note requests from the clipboard, Shelf and OCR, and each request
is removed after delivery. The helper follows the MakiDesk theme through a small
shared theme document and distributed notification. Text sent from the
shelf or OCR therefore becomes a **new note** (`NotesStore.addNote`): the draft
the user has open is never mutated. The clipboard panel's paste fallback still
inserts at the cursor through `NotesInsertionPolicy` / `NotesInsertionQueue`, so a
note whose body is still loading cannot publish its placeholder over the draft.

`NotesMarkdownFormat` (T65) turns the editor's formatting commands into values —
the range to replace, the replacement and where the selection goes — on UTF-16
ranges, so emoji never split a marker. The editor applies the result through
`shouldChangeText` / `didChangeText`, which keeps it one undoable edit and lets
the store and the syntax highlighter treat it as typing. The model never writes
Markdown: this pure code does, and T66 serialises into it.

`NotesRewriteController` (T66) selects Apple Intelligence or the local Ollama
`/api/chat` engine from shared preferences. Apple Intelligence uses a structured
Foundation Models schema; Ollama streams complete Markdown. The **Polish
Markdown** action preserves the source structure and asks for minimal language
corrections. Rewrites stream into the preview with a generation guard; switching
notes or closing the panel ends the session. Apply reaches the editor as one
undoable edit. The engine remains injectable for deterministic state-machine
checks.

`ClipboardHistory` polls `changeCount` and stores text entries directly. An image
is read as bytes on the main actor, then decoded, thumbnailed and hashed on a
worker; the generation and `changeCount` are checked at publication, so a copy
that arrives during the decode wins. The budget counts the original bytes plus
the thumbnail; pins are exempt from eviction and from _Clear_, and the list and
the pins stay in memory.

`TextRecognitionController` (T41) reads text with Vision from four sources —
the selected area (shared selector), the window under the pointer, the frontmost
window and the whole screen — and from an image the caller already has (shelf,
screenshot library) or copied on the clipboard (`ClipboardImageSource`, decoded
off the main actor and downscaled before Vision). One pipeline: take or receive
a picture, recognize once, deliver once, with the generation checked at
publication. `TextRecognizer` prepares images inside its actor: it enlarges a
long side under 800 px by up to 3× and caps either direction at 4096 px. Vision
observations are grouped greedily into rows using their vertical centers and
median box heights, ordered top to bottom and then left to right, joined with
spaces within a row, and separated by a blank line when the vertical gap is
over 1.5× typical line height. Same-baseline columns therefore read across a
row. Candidates below 0.3 confidence are omitted when other blocks exist; a
sole candidate is retained. `TextRecognitionController.windowUnderPointer` is
the pure rule for the window source and is tested without a desktop.

`HUDController` keeps what is on screen in two lanes (`HUDStack`): sticky
notices the user must dismiss, and transients that expire. The budgets are
separate, so a sticky notice never blocks the queue and a burst never pushes an
unread error away; one `layout()` stacks progress, sticky notices and
transients together. A transient notice is click-through; a sticky one is a
small interactive card, closed by a click anywhere on it (the ✕ is drawn as a
hint, not as a separate target), and it can carry `HUDAction`s that are rendered
as their own buttons and dismissed once used. `HUDStickyPolicy` owns the "nothing sticky by
default, errors if the option is on" rule and `HUDTiming.duration(for:base:)`
returns `nil` for a sticky notice.

`TimerController` (T61) owns the timers, one beat and one card. `TimerBoard`
holds deadlines as absolute instants — a countdown and an "until 8:30" timer are
the same thing once started — and `TimerText` owns the formats and the parser
(`25m`, `1h 30m`, `8:30` as a time of day). The 1 Hz timer exists only while
something is running; every remaining time is read from the deadline, so a
sleep or a clock change cannot make it drift, and expiry is decided against the
wall clock. `TimerStore` writes the same structs to `timers.json` from a serial
queue on every change after restoration and again on termination. The controller
waits for the initial read before flushing an empty board, merges timers started
during loading with the saved list, and leaves unreadable files untouched.
`TimerRestore` is the pure rule a launch applies to them: a running timer carries
on with what its deadline
leaves (the time the app was closed is part of the subtraction), a paused one
comes back paused, and one whose deadline passed while the app was closed is
reported once instead of being dropped. `TimerProximity` is the pure hysteresis
behind the card stepping aside: hidden within 70 pt of the pointer, back only
beyond 140 pt and after 0.4 s, so a pointer resting on the boundary cannot make
it flicker. A global `mouseMoved` monitor covers the moving pointer while the
card is on screen, and the same 1 Hz beat samples `NSEvent.mouseLocation` as the
fallback; both stop with the last timer.

`ChecklistController` (T59) owns one small card: a borderless, non-activating
panel at the floating level, in every space, sized to its content and placed in
a corner by `ChecklistSettings.frame` (the same corner arithmetic the notices
use). `Checklist` holds the items and their rules — trim, 200 characters per
item, 50 items, one-step and whole-row drag-to-slot moves, clear completed, the
plain-text copy — and `ChecklistFile` writes them atomically to `checklist.json`
from a serial queue, setting an unreadable file aside as `.bak`.
`ChecklistStore` distinguishes an in-flight load from a completed restore.
Mutations and writes require the completed restore, so hiding or quitting
before it finishes cannot overwrite saved items with the initial empty list.
Read errors remain distinct from a missing file and show a retry action; failed
writes are reported in the card and can be retried. Repeated opens coalesce the
load. After restoration, changes are debounced for 250 ms, hiding enqueues a
save, and normal termination flushes the serial queue synchronously, including
intentionally empty lists. Ticking never
activates MakiDesk; clicking the list takes the keys and shows the add field, and
`Esc` closes the card, with `PanelFocusReturn` giving the keys back. The add
field exists only while the card is key, which keeps the resting height to one
line of list. `ActiveDisplayTracker` reports the display of the newest window
focus or pointer move; the card listens and re-places itself, and the switcher,
search, notices and mini map ask the same tracker when they open. The card is
SwiftUI in an `NSHostingView` and the controller re-measures it after each
change, so the list grows and shrinks with its content.

### Apple Passwords integration

**Status: blocked for the current local build; extension support is not implemented.**
The browser has no application-owned password manager. The experimental
`ASAuthorizationPasswordProvider` focus bridge was removed: this API requests
credentials for the application through trusted app/website associations, not
for arbitrary sites visited by a browser. Changing a JavaScript field detector
cannot grant access to Google or other unrelated website credentials.

The intended integration is Apple's iCloud Passwords web extension plus its
system native-messaging helper. Read-only inspection on 2026-11-12 of
`PasswordManagerBrowserExtensionHelper` on this Mac confirmed parent launch
constraints accepting either `com.apple.developer.web-browser.public-key-credential`
or an approved signing identifier and team. The current
`com.makidesk.app.browser` bundle has neither the managed entitlement nor a
TeamIdentifier and is not in the helper's allowed identities. No helper was
launched and no passwords were requested during this inspection.

The next prerequisites and implementation steps are:

1. Obtain Apple's approval for a stable browser signing identity. The managed
   capability request requires the Account Holder of an organization Apple
   Developer account. Alternatively, Apple documents a browser allowlist
   contribution process that requires an OS update to take effect. Neither
   route is completed; a self-signed or ad hoc entitlement is not approval.
2. Register and implement HTTP/HTTPS URL opening in the helper, as required by
   Apple's browser eligibility criteria; preserve URLs arriving before startup
   and do not change the user's default browser.
3. Add a store-owned `WKWebExtensionController`, extension installation and
   permission UI, tab/window adapters and lifecycle events, and teardown. Attach
   the controller to every new or rebuilt web-view configuration.
4. Implement the extension's native-messaging transport to the Apple helper,
   with extension identity checks, bounded framed messages, cancellation and
   child-process teardown. Keep system authentication and pairing in Apple's
   UI; do not introduce an application password store.
5. Verify pairing in an authorized signed bundle, then login suggestions,
   multi-step forms, cancellation, navigation and tab teardown. Password
   changes and saving new credentials require separate verification; a working
   login fill alone does not establish them.

There is no extension host or native-messaging transport in this version. Work
on that host is deferred until an authorized identity is available, so the
local build does not expose a nonfunctional installation or pairing flow.

References:

- [Apple: app access to saved passwords](https://support.apple.com/en-lamr/guide/security/sec8762eb992/1/web/1)
- [Apple: browser managed capability requirements](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.web-browser.public-key-credential)
- [Apple: iCloud Passwords helper launch restrictions and browser allowlist](https://github.com/apple/password-manager-resources#how-apple-uses-web-browser-extension-distribution-information)
- [Apple: WKWebExtensionController](https://developer.apple.com/documentation/webkit/wkwebextensioncontroller)
- [Firefox integration source](https://github.com/au2001/icloud-passwords-firefox)
- [Crest: signed release and development build limitations](https://crestbrowser.com/guides/icloud-passwords/)

## Pointer effects

`PointerEffectController` owns three things that share one surface per display:
a one-shot pulse (`⌃⌥⇧P`), a selected presentation style that follows the pointer
while the mode is on (`⌃⌥⇧X`; five minutes by default, or no deadline when the
length is `0`), and a ripple on click. `PointerEffect.swift` holds the decisions
as values — pulse timing and ring stagger, a bounded/de-duplicated trail, display
choice for a point (including the gap between displays), the local point on a
negative-origin display, radius clamping, the follow factor, and the particle/orbit
tuning (a count turned into an emitter birth rate, a size turned into a sprite
scale, dot sizes and the radius that leaves room for them) — so they are tested
without a window server.

The renderer owns an explicit Core Animation root layer. The surface is one borderless, non-activating `FloatingPanel` per `NSScreen`,
at `statusBar + 1`, `ignoresMouseEvents` for its whole life, in every space and
over full-screen windows. The ring is a `CAShapeLayer` and radial glow; the
ribbon is a short filled path (at most 26 samples); particles use one
`CAEmitterLayer`; orbit dots rotate as a single child layer; spotlight is a
static dark layer with an even-odd circular mask. The click ripple and pulse
are transient Core Animation layers. Only the spotlight shades the full display;
the others update small layer properties and do not redraw a full-screen view.
The follower samples the pointer at 60 Hz only while it is moving (or while a
button is held, because a native drag can swallow `mouseMoved`), and stops about
a second after the pointer settles. A 150 ms watcher remains while presentation
mode is on and restarts the follower if a global mouse callback is missed; when
stationary it only compares the in-memory pointer location. The global and
local mouse monitors and idle watcher exist only while presentation mode is
on; a pulse installs no
monitor or timer, and a generation counter stops a late pulse from clearing a
newer one. Presentation expiry has its own generation too, so a cancelled
finite deadline cannot stop a later unlimited session. The idle watcher
re-shows a missing surface, and application activation reorders it above newly
activated windows without taking focus. Reduce Motion
replaces the ribbon/particles with a static ring and pauses orbit rotation. Sleep,
screen sleep, screen lock and a display parameter change tear the surfaces down
instead of leaving a transparent high-level window behind; the panel is
excluded from the app's still captures by window number, while recordings keep
the cursor and the effect.

No Accessibility, Input Monitoring or Screen Recording is involved: only
`NSEvent.mouseLocation`, and a panel that never takes a click. The pointer is
never logged or persisted.

## System monitor

`SystemMonitor` is separate from `WorkspaceStore`: it changes on its own clock
and the menu-bar label must not be rebuilt under an open menu. One utility
queue reads the start-up volume once a minute (`URLResourceValues` first, which
supplies the purgeable allowance Finder counts, then `statfs`) and, while CPU
alerts are on, samples every 15 seconds: cumulative `host_statistics` ticks for
the machine and `proc_listpids`/`proc_pid_rusage`/`proc_pid_bsdinfo` for each
process. A full scan of a few hundred processes measured about 0.15 ms. Only
value types cross to the main actor. A lifecycle counter and a CPU-timer
generation make late results unpublishable after a restart or a wake; waking
also drops the tick and per-process baselines and resets the policy, so a
slept-through gap cannot look like sustained load.

`ListeningPortsReader` runs `/usr/sbin/lsof -nP -iTCP -sTCP:LISTEN -Fpcn` with a
fixed argv, no shell and a three-second ceiling; stdout is drained on its own
queue so a long list cannot fill the pipe. `ListeningPortsParser` turns the
records into values (pid, port, process, deduplicated addresses) and is tested
without a process. The window reads on open and on Refresh only; termination is
a confirmed `SIGTERM`, never `SIGKILL` and never `sudo`.

`SystemAlertPolicy` turns two samples into at most one notice. A process is
sustained when it has been at or above the threshold for the window (10 minutes
by default) with at least three consecutive samples; two quiet samples reset
the episode; one notice per process per cooldown (30 minutes), five minutes
between different processes; a snooze keeps the episode alive. Per-process
percentages are shares of one core; the machine figure comes from the tick
delta. Root-owned processes answer `EPERM` to `proc_pid_rusage` and are never
named: when the machine total is high and the readable processes explain less
than half of it, the notice is attributed to "System processes". The policy is
pure and tested at arbitrary clock speeds without a real process.

The menu-bar label keeps the last disk figure while
`NSMenu.didBeginTrackingNotification` holds; the newest value is flushed on
`didEndTracking`, because replacing the label's view under an open menu closes
it. Notices go through `HUDController`; the optional second copy is posted by
`SystemNotifier`, whose `UNUserNotificationCenter` is created only for a bundled
app so `swift run` and the test runner never touch it. No process name, path or
command line is logged.

## Keyboard sound feedback

`KeyboardSoundController` owns the opt-in setting and Input Monitoring state.
It does not request access on launch: the user must turn the feature on first.
The listen-only Core Graphics event tap runs its run loop on a dedicated thread
and subscribes to key-down and key-up. Its callback reads only the virtual key
code and event phase; a lock-protected bounded queue tracks held keys, suppresses
autorepeat and schedules one drain on the serial audio queue. The selected
trigger mode decides whether to play on press, release or both. The audio queue
owns the `AVAudioEngine`, generated buffers, optional imported PCM pack and
volume. Imported ZIPs are read by member name, accept safe relative paths for
packs with one audio file, are bounded by a 100 MiB archive/audio limit, and are stored
under Application Support with the pack license and a normalized config. V2
timing ranges map to macOS virtual key codes and are sliced into PCM buffers.
The library loads pack metadata and decodes only the selected pack for normal
playback; per-pack press/release audition decodes the chosen pack on a worker
and submits its representative clips to the shared audio queue. The user can
delete imported pack directories from the library; deleting the active pack
selects another available pack or returns to synthesized playback. A pool of
32 player nodes mixes concurrent sounds and replaces the oldest scheduled voice
when the pool cycles. OGG conversion uses a local Homebrew FFmpeg executable.
ZIP import runs off the main actor. Turning the feature off clears queued/held keys, invalidates the
tap, stops audio, and persists the disabled setting. Permission is checked
again when MakiDesk becomes active so a grant made in System Settings can start
the feature without polling.

Synthesized press/release tones have distinct timbres. No soundpack is fetched
over the network. Neither the listener nor the audio path stores characters,
typed text, application identity or key event history.

## Permissions

- **Accessibility** — AX window discovery/frames, `CGEvent` for clipboard paste,
  the shelf's global shake monitor and bounded target hit-tests for window drag.
- **Input Monitoring** — optional, for Keyboard Sounds or Drag from anywhere;
  requested after the user enables the corresponding feature. The sound tap is
  listen-only; the drag tap may suppress/rewrite only mouse events in an ⌥ drag.
- **Screen Recording** — ScreenCaptureKit previews and the content measure.
- **No sandbox** — the app is distributed outside the Mac App Store. A sandboxed
  build would not be able to drive other apps' windows this way.

macOS keys TCC grants on the app's code identity. A stable signing identity and
bundle id keep the grants across rebuilds (`task cert` / `task sign`).

## Dependencies

The notes editor links a syntax runtime and nine grammar packages. Their exact
versions are pinned in `Package.resolved`; their licences and copyright notices
are in [THIRD_PARTY_NOTICES](../THIRD_PARTY_NOTICES.md). The JavaScript, Python and
CSS external scanners are vendored in `Sources/GrammarScanners` because the
upstream SwiftPM manifests look for `scanner.c` relative to the current working
directory and leave it out of a normal build. The highlight queries are embedded
in `NotesGrammarQueries.swift` to avoid resource-bundle packaging.

## Tests

`swift test` runs the SwiftPM test target. The suite covers geometry (ladders,
grid, spiral, treemap), the advisor and weights, group/scene logic, window
identity, content scores, the palette geometry, notes persistence and external
drafts, grammar compilation, clipboard history, shelf shake and shelf item
behaviour, focus-border placement, timers (formats, deadlines, the launch
restore rule) and the shortcut catalogue. `swift test --package-path Docker`
covers the Docker CLI runner, JSON parsers, Compose grouping, prune policy,
exec validation and log buffer. At the time of writing: **1194 tests** in the
main target.

## Design notes

- `NSSplitView` was replaced by a small custom split for the notes sidebar: the
  split view ignored its divider position once the panes used Auto Layout.
- Terminal's root sidebar uses the same constraint-backed layout pattern. Its
  draggable divider keeps the sidebar at 220 pt initially, with 160 pt minimum
  sidebar and 360 pt minimum terminal content; the footer's intrinsic width no
  longer determines the divider position.
- Notes panes use TextKit 1 deliberately: the line-number ruler reads the layout
  manager, and a whole-document parse with a 120 ms debounce is enough for a
  scratchpad.
- A note draft is replaced by writing a temporary file, flushing it, renaming it
  over the old one and flushing the directory entry. The cycle runs on the
  persistence queue after a 400 ms quiet period, with a two-second maximum
  interval during continuous typing, so durability does not touch the main
  thread; the panel flushes again when it loses key focus.
- External-file notes keep a SHA-256 digest of the last content MakiDesk read or
  wrote in the session metadata. After restart, saving compares the current file
  with that digest before writing, preserving edits made by another app.
- The app never stores window thumbnails or clipboard content on disk.

## Known constraints

- Layout commands act on each window's own display: the set is split by
  display and each display is arranged in its own area, so a command never
  pulls a window onto another monitor. There is still no command that lays out
  several displays as one canvas or moves a window between them.
- macOS has no public API to move a window between Spaces.
- Accessibility support varies by app; some windows reject frames or expose no
  title. The app reports a refusal instead of silently leaving a gap.
- The current release binary is arm64-only and locally signed; see
  [Distribution](DISTRIBUTION.md) for the notarized release path.
