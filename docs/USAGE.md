# MakiDesk — usage guide

MakiDesk is a menu-bar app that works on the windows you already have. There is
no separate canvas and no fake desktop: every command moves a real macOS window
through Accessibility.

- [Getting started](#getting-started)
- [Window tiling](#window-tiling)
- [Focus border](#focus-border)
- [Focus dim](#focus-dim)
- [Layouts](#layouts)
- [Window switcher and search](#window-switcher-and-search)
- [Groups](#groups)
- [Focus](#focus)
- [Peek](#peek)
- [Notes](#notes)
- [Checklist](#checklist)
- [Timers](#timers)
- [Opening applications](#opening-applications)
- [Command box](#command-box)
- [Terminal](#terminal)
- [Homebrew](#homebrew)
- [Docker](#docker)
- [Browser](#browser)
- [BLE scanner](#ble-scanner)
- [Clipboard history](#clipboard-history)
- [QR codes](#qr-codes)
- [Shelf](#shelf)
- [Dropzones](#dropzones)
- [Screenshots](#screenshots)
- [Annotated screenshots](#annotated-screenshots)
- [Text from the screen](#text-from-the-screen)
- [Colour picker](#colour-picker)
- [Measure](#measure)
- [Disk and CPU](#disk-and-cpu)
- [Ports](#ports)
- [Notifications](#notifications)
- [Settings](#settings)
- [Keyboard shortcuts](#keyboard-shortcuts)
- [Troubleshooting](#troubleshooting)

## Getting started

1. Launch MakiDesk. It appears in the menu bar, not in the Dock.
2. Open the menu-bar icon and choose **Settings** (or accept the first-run
   setup window). Grant **Accessibility** so MakiDesk can read and move other
   apps' windows, and **Screen Recording** for live previews and the
   content-weighted layout.
3. Press `⌥⇥` for the window switcher, `⌃⌥N` for MakiDesk Notes, or use the window
   shortcuts below from any app.

Windows opened by a shortcut or the menu — Notes, Screenshots, Keyboard
Shortcuts, Notification History — appear on the active display. The cards that
stay on screen (checklist, countdowns, mini map) and the panels that open on
demand (switcher, search, notices) follow the **active display** too: the
monitor of the last window focus or pointer move, so moving to a display and
clicking or pointing there is enough to bring them along. If they were last
used on another display, they open centered on the active one; otherwise they
keep their last position.

The permissions are standard macOS TCC permissions: MakiDesk cannot grant them
itself, and you can revoke them at any time in **System Settings ▸ Privacy &
Security**. The app is not sandboxed; see [Privacy](PRIVACY.md).

If a shortcut is taken by another app, Settings ▸ General shows how many were
registered and how many were blocked. Record a different combination in
**Keyboard Shortcuts…** (or close the other app); MakiDesk cannot override it.

## Window tiling

These shortcuts act on the frontmost window and are global (they do not require
MakiDesk to be focused):

| Action | Shortcut |
|---|---|
| Left / right half | `⌃⌥←` / `⌃⌥→` |
| Top / bottom half | `⌃⌥↑` / `⌃⌥↓` |
| Whole height / whole width (both arrows held) | `⌃⌥↑`+`↓` / `⌃⌥←`+`→` |
| Top-left / top-right quarter | `⌃⌥U` / `⌃⌥I` |
| Bottom-left / bottom-right quarter | `⌃⌥J` / `⌃⌥K` |
| Center → full screen → golden (cycle) | `⌃⌥↩` |
| Center | `⌃⌥C` |
| Golden ratio | `⌃⌥P` |
| Toggle full screen | `⌃⌥F` |
| Minimize | `⌃⌥M` |

**Both arrows at once: the whole axis.** Hold `⌃⌥` and press `↑` and `↓`
together — the window takes the whole height of the screen and keeps its width
and horizontal position; `←` and `→` together do the same for the width, keeping
the height. The second arrow of the pair completes the chord: one arrow alone is
still the single step below. Remapping or turning off either arrow of a pair
turns its chord off, so no unexpected key can stretch a window.

**The arrow keys walk a ladder.** `⌃⌥←`/`→` step the window horizontally and
`⌃⌥↑`/`↓` vertically through the golden/half/full positions. Horizontal steps
change only the width and x, vertical steps only the height and y, so a window
can be resized inside a corner without touching its other dimension. Each press
shows the position it would give the window in the same overlay the drag snap uses,
and the window moves once, when every key of the chord is released. A run of presses
walks the ladder over that overlay, so the window never passes through intermediate
frames. The both-arrows chords are previewed the same way. The centered overlay
shows a large screen proportion label (such as `1/2`, `1/4`, `Golden φ` or `Full`),
the size in points and the percentage of each screen axis. The mouse snap overlay
shows the same proportion and size details. Keyboard previews also note when the
app's minimum size is what keeps the window from going smaller. Past the
horizontal ends, another press moves the window to the nearest display in that
direction when one is connected. Once the window reaches minimum height, another
up/down press moves it to the nearest display above/below. If there is no display
in the requested direction, the ladder keeps its previous edge behavior; past
the bottom it minimizes the window. On the destination display the window keeps its size and
shrinks only where the display cannot hold it.

**Drag to snap.** Hold the snap key while dragging a window (⌥ by default) and
an overlay previews the frame the window will take. It snaps to the same
half/golden positions the keyboard uses. Choose the combination, or turn the gesture
off, in **Settings ▸ Windows** (Placement): six combinations are offered, with
⌥ as the default. Control is not offered because `⌃`-click is macOS's secondary
click.

To move and snap a window from anywhere inside it, enable **Drag from anywhere
with ⌥** in the same section. This uses ⌥ for both actions: the window follows
the pointer, and releasing it while still holding ⌥ snaps it to the nearest
half/golden position under the pointer. Preview and final snap use the same
pointer position, including when crossing displays.
Releasing ⌥ before the mouse leaves the window at its free-drag position. This option asks for Input
Monitoring; without that permission the existing title-bar snap gesture remains
available. A click with ⌥ and no drag is replayed to the target window. Drags
that begin on Finder file icons, links or title-bar controls keep their native
action; start the window drag on the surrounding surface. While this feature is
enabled, MakiDesk temporarily turns off macOS's own ⌥-tiling and restores the
previous setting when you turn the feature off. A manual change under
**Settings ▸ Windows ▸ macOS** takes precedence.

The mini-map shows connected displays in their relative positions and sizes.
Window boxes use solid outlines and translucent fills; the focused window has a
more opaque fill and the theme accent around it. In the switcher, the selected
window card also highlights its matching box in the mini-map, and its title is
shown below the display overview. If the checklist card already sits in the
corner the mini-map would use, the map steps below it (or above, in a lower
corner) with a small margin, and only moves beside it when there is no room
that way.

**macOS tiling.** macOS also tiles a window dragged with ⌥. MakiDesk turns this
off while **Drag from anywhere** is enabled and restores the previous value
when disabled. Settings ▸ Windows ▸ macOS can override this behavior manually.
The macOS option lives in System Settings ▸ Desktop & Dock ▸ Windows.

The **gap** setting (Settings ▸ Windows) is the space kept between tiled
windows and at the screen edges. Layout commands act on the windows in view on
each screen, one display at a time; a window's own shortcuts follow the screen
it is on. Unplugging a monitor rescues its windows to a remaining screen without
overwriting the group's layout; plugging it back restores the arrangement saved
for that display set. After wake, if an external display has not reconnected yet,
MakiDesk leaves windows in place instead of shrinking them to fit the laptop
display; a later display change triggers another reconciliation. macOS does not
let an app move a window to another Space,
so MakiDesk never pretends
to.

## Focus border

MakiDesk can outline the focused window in the theme accent, so the window
receiving your keys is obvious even when several windows look alike.

- **Settings ▸ Windows ▸ Focus border** turns it on or off and sets its width
  (1–8 pt). The **Window** menu has the same on/off switch.
- The border follows the window while it is moved or resized, and covers
  MakiDesk's own windows too: Settings, Notes, Clipboard, Shelf and Keyboard
  Shortcuts. Transient overlays such as the switcher keep their own look.
- It is hidden for full-screen windows, when the desktop is focused, and for
  windows that cannot take keyboard focus.
- It uses the Accessibility permission only; no extra grant is needed.

## Focus dim

Where the border marks the window, the focus dim takes the rest of the screen
away: a dark veil covers everything stacked **below** the focused window, which
itself and everything above it stay clear. Off by default.

- `⌃⌥⇧D` toggles it; the **Window** menu has the same switch. **Settings ▸
  Windows ▸ Focus dim** sets opacity (10–80%), fade, colour, what stays sharp
  (the focused window, the whole app, or a set of **selected windows**), whether
  every display is lit or only the active one, whether clicking the desktop dims
  everything, and whether switching apps ends it.
- Nothing is measured per window: the veil is a full-display panel ordered under
  the target, so moving or resizing it needs no update. Menu bar, Dock and
  MakiDesk's own panels sit at higher levels and stay bright; the veil is left
  out of screenshots, recordings and screen sharing.
- **Selected windows**: open the switcher (`⌥Tab`) and **⌥-click** each window
  that must stay sharp — or move with the arrows and press **⌥K**. Every pick
  gets an eye badge and the veil behind the palette follows at once, so the
  palette stays open until you have the set you want. Then choose *Selected
  windows* under **Keep sharp**; if the veil is already up, the first pick
  switches it for you. No group and no layout command is involved.
  When the switcher closes, the picked windows are brought forward — macOS only
  lets a background window come on top by activating its app, so the apps are
  activated in reverse pick order and the first pick ends in front, with the
  keyboard on it. If instead you activate a window from the switcher, that
  window keeps the keyboard: the set is brought forward first and the window you
  chose goes above it, so the set stays sharp right under the window you are
  using. The veil then sits under the lowest of them on each display,
  so the whole set stays clear and everything below it is dimmed. Moving or
  resizing a picked window needs no update: it stays above the veil. The set is
  brought forward once per pick, not again when you later choose another app.
  It lives for the session: a minimised window is skipped while it sits in the
  Dock and rejoins the set when it comes back, a closed one drops out, and when
  nothing is left the veil comes down. In *Only the active display*, only the
  first window you picked stays lit and the other displays go fully dark.
- A full-screen window covers the veil, so the effect is simply absent there.
  Reduce Transparency turns the veil solid; Reduce Motion removes the fade.
- It needs Accessibility to know the focused window, and falls back to the
  frontmost app's topmost window when it is unavailable. No Screen Recording
  permission is involved.

## Pointer effects

Two overlays MakiDesk draws itself, for finding the pointer and for showing it
to someone else. Neither asks for a permission: the pointer is read in memory
through global mouse events plus a low-rate movement check while a presentation
is active, and nothing is captured, written or logged. The 60 Hz follower only
runs during movement, while the lower-rate check can restart it if a global
event is missed.

- `⌃⌥⇧P` — **Locate pointer**. Three rings expand from the pointer for about a
  second, on the display it is on, then disappear. It installs nothing that
  outlives the effect, and it works while MakiDesk is not the active app.
- `⌃⌥⇧X` — **Pointer effects**. The selected style follows the pointer for five
  minutes, or until the shortcut is pressed again; with **No time limit** on it
  stays on until you stop it. The **Window** menu has the same switch and a style
  submenu, a notice confirms it, and a timed presentation stops by itself at the
  deadline, so it cannot be left running by accident. A click leaves a ripple.
- **Settings ▸ Panels ▸ Pointer** chooses the presentation style: **Ring** (an
  halo in the theme accent), **Ribbon** (a short tapered trail), **Particles** (small
  sparks, brighter while moving), **Orbit** (dots circling the pointer) or
  **Spotlight** (the screen dimmed around a clear circle). It also sets size
  (24–80 pt), intensity, pulse duration, presentation length (1–30 min, or no
  time limit), click ripple and whether capture apps that honour the window
  sharing type see the effect. Particles have their own count (10–160) and size
  (3–14 pt); orbit has a dot count (1–8) and dot size (3–16 pt). **Test pulse**
  previews the current size and intensity.
- The effect stays on the display the pointer is on; it is not carried across the
  gap between two screens. A resolution change rebuilds it, a sleep closes it,
  and the monitors exist only while the mode is on.
- The system pointer stays above every window and is never replaced: effects
  are drawn around it, not over it. Its size and colour remain the ones in
  macOS's Accessibility ▸ Display ▸ Pointer.
- Still captures taken by MakiDesk leave the effect out: the capture is made
  without the system cursor, and an effect alone would be a ghost. Recordings keep
  the cursor and the effect. The capture option above covers other pipelines
  only when they honour the window's sharing type; some recorders ignore it.
- Reduce Motion turns pulse and ripple into fades, shows a static ring instead
  of a moving ribbon or particles, and stops the orbit rotation. The spotlight
  remains a static dim with a clear circle.
- Off means off: with no presentation running, nothing samples the pointer and no
  monitor or timer exists.

## Layouts

With three or more windows in view, MakiDesk can lay them out as a set:

| Layout | Shortcut | What it does |
|---|---|---|
| Grid | `⌃⌥G` | Equal cells. |
| Golden spiral | `⌃⌥S` | A lead window in the widest slot, the rest around it. |
| Suggested | `⌃⌥A` | The advisor chooses grid or spiral from the number of windows, the content measure, the kind of app and the window sizes, and says why. |
| Content-weighted | `⌃⌥⇧G` | A squarified treemap whose areas follow each window's weight. |

The same commands are in the menu **Layout** and in the **Actions** column on
the right of the window switcher — **Tile / Golden / Content / Auto / Focus**.
When windows are ticked in the switcher, the command applies only to those;
otherwise it applies to every window in view. The **selected windows** variants
are in the menu.

Every layout is applied **per display**: windows stay on the display they are
on, and each display gets its own cells, spiral slots or treemap. The golden
spiral's six-slot cap is per display too. A window can still be moved to another
display with the arrow ladder, but a layout command never does it.

Layouts respect the size floor an app has already shown. A window that cannot
fit a cell is left where it is, and the rest are placed without it; the status
line says when some did not fit. The keyboard ladder stops at that floor instead
of asking for a size the app will refuse, and a half or quarter that is smaller
than the floor is still reported rather than silently shrunk.

A layout command reports once, after every window has answered: how many took
their frame, how many kept their size, and whether any frames overlap, come
closer than the gap or fall outside the display. A newer command replaces the
waiting verdict.

For a few seconds after a layout, if an app moves a window off its slot,
MakiDesk puts it back once. If the app does it again straight away, MakiDesk
stops and leaves the window alone instead of trading writes with the app. A
press, a drag, a display change or a new command ends that watch immediately.

**Suggested layout.** Settings ▸ Layouts has *Ask before using the suggested
layout*. With it on, `⌃⌥A` shows the advice and its reason and waits; running it
again (or applying it from the menu) accepts. With it off, it applies at once.
Without Screen Recording there is no content measure and the advisor falls back
to a grid.

**Content-weighted layout.** Each weight is
`prior(app kind) × clamp(0.7 + 0.6 × score / median, 0.5…2.0)`, where the score
is the same edge-energy measure used for the golden spiral and the median is
over the measured windows. A window that could not be measured keeps factor 1,
so without Screen Recording the layout follows the priors alone. The priors are
the seven sliders in Settings ▸ Layouts: editor, terminal, browser, chat,
document, video and other (0.5–2.0). The command needs at least three windows;
it says so in the HUD below that.

The advisor proposes Content only when at least one window is measured and the
spread is clear: the busiest window has twice the score of the runner-up, or
the heaviest weight is 1.6× the lightest. It never proposes Content for two
windows or without a measurement.

## Window switcher and search

| Action | Shortcut |
|---|---|
| Switcher (browse) | `⌥⇥` |
| Switcher backwards | `⌥⇧⇥` |
| Search | `⌥Space` |

The compact switcher is always centred on the display it opens on. A shown mini-map
is drawn above it where the two overlap; move the map in Settings if that gets in the way.

The switcher is a grid of **live previews** of every window, with a groups
column on the left (hide it in Settings ▸ Panels). Each card puts the preview on
top and, underneath, the app's icon beside the window title and the app name,
with the name a little larger than the title. Automatic columns follow the
window count in the compact panel. The full-screen layout uses the same card
sizing and adds as many columns as the display has room for (up to 8), so a wide
screen shows more cards instead of a small grid in the middle; cards never get
smaller than in the compact switcher, and a larger maximum card size can make
them bigger. A fixed column count is always honoured, and maximum card size
still caps how large a card may get.

- Move with the arrows; **release ⌥** or press `↩` to open the highlighted
  window. With a remapped switcher shortcut, release its own `⌃`, `⌥` or `⌘`
  instead (`⇧` only picks the direction). `Esc` closes (if a group is being edited, it leaves the group first).
- **Space** turns the switcher into a search with the text field focused. Type
  to filter; `↩` opens the highlighted result.
- **Search also finds applications.** The same text filters the `.app` bundles
  installed in `/Applications`, `/System/Applications` and `~/Applications`.
  Matches appear in an **Applications** shelf between the field and the windows,
  with the app icon, its name and the executable name. `↑` from the first window
  row steps into the shelf, `←`/`→` choose an app, `↩` or a click launches it, and
  `↓` returns to the windows. When no window matches, the first application is
  selected already, so `↩` launches it. The inventory is read locally, kept in
  memory and refreshed after a couple of minutes; nothing about it is stored.
- **The field also calculates.** An expression shows a `= …` chip before the
  applications: `12 * 3`, `15% of 80`, `12 cm in in`, `30 °C in °F`, `2 GB in
  MB`. `↑` from the windows reaches it (and it is selected already when nothing
  else matches), then `↩` copies the result, unit included. A `%` after a number
  is a percentage; `mod` is the remainder. Currency conversion is deliberately
  absent: exchange rates need the network, and MakiDesk does not use one.
- **⌘1…9** picks a group from the column; clicking a group does the same and
  ticks its members. **⌥1…9** adds or removes the highlighted card from the
  group being edited. With a group selected, **Return** recalls it (`⌘↩` while
  searching).
- The **Actions** column on the right lists the keys of the current mode and
  the layout buttons; with a group being edited they act on the ticked windows
  (all in view when none is ticked). Its width never changes, so switching
  between browsing, searching and choosing an application does not move the
  grid; on a screen too narrow for the words it becomes a strip of icons and
  the words move to the tooltips.
- While browsing, `⌥Q` closes the highlighted window, `⌥⇧Q` quits its app
  (unforced, so save prompts appear) and `⌥M` minimizes it. **⌫** resets the
  selected group, with a confirming second press.
- Picking a minimized or off-screen window brings it back on screen.

Settings ▸ Panels controls the switcher: live previews, per-app colours, the
theme, columns (Automatic or 2–8), maximum card size, opacity and the full-screen
layout. **Size follows the number of windows** makes the previews larger when
few windows are open: one window takes the whole maximum, two a little less, and
from nine windows on about 70% of it. The count is the windows open when the
switcher opens, not the search filter, so typing does not resize the panel; the
profile never goes above the maximum or below 80 pt, and a fixed column count
still decides the grid. Previews need **Screen Recording**; without it the cards
fall back to app icons. The full-screen switcher uses the same `⌥⇥` / `⌥Space`
keys.

## Groups

A group is a saved set of windows. It remembers the arrangement you gave its
windows — it does not invent a layout.

| Action | Shortcut |
|---|---|
| Recall group 1…9 | `⌃⌥1…9` |
| Add / remove the front window from group 1…9 | `⌃⌥⇧1…9` |

Recalling a group brings its members back where they were and puts the windows
outside the group away (a hidden app, or a minimized window). The **Groups**
menu has the same commands plus *Leave Group*, *Rename*, *Empty Group* and the
flat recall list. The switcher's groups column edits the same groups: click a
group to tick its members, `⌘1…9` picks one, `⌥1…9` adds or removes the
highlighted card.

If you do not use groups, **Settings ▸ Panels ▸ Window switcher** turns the
column off: the palette narrows to the cards, the badges on the thumbnails go
with it, and the informative notices (added, removed, recalled, left, cleared)
fall silent. A group that is empty, or whose windows are gone, is still reported
when you ask for it, and `⌃⌥1…9`, `⌃⌥⇧1…9` and the menu keep working. The same
section can hide just the groups with no windows while keeping the column.

The arrangement a group restores is the last arrangement its windows had — move
them by hand or run a layout while the group is on screen and that is what comes
back. Groups are stored locally in `groups.json`; they are not shared or uploaded.

## Focus

Focus keeps only the windows in use and puts the rest away:

| Action | Shortcut |
|---|---|
| Send the front window away | `⌃⌥⇧V` |
| Everything back | `⌃⌥⇧A` |
| Undo one step | `⌃⌥⇧Z` |

**Focus Selected Windows** is in the menu: it uses the windows last selected in
the switcher. What leaves the screen is per window and always reversible; the
*Everything back* command restores the whole scene. The Focus menu shows what is
currently in use.

## Peek

Designate one window and hold a key to see it while you work:

| Action | Shortcut |
|---|---|
| Designate / undesignate the front window | `⌃⌥⇧H` |
| Peek while held | `hold ⌃⌥H` |

Designating puts the window away (the app hidden, or the window minimized) and
`⌃⌥H` shows a live overlay until you release. If the window is already on
screen, the HUD says so; if it was closed, the last in-memory image is shown as
*no longer open*. `⌃⌥⇧K` or the **Peek** menu clears the designation. Nothing about the
peek is written to disk.

## Notes

`⌃⌥N` opens **MakiDesk Notes**, a separate app window that appears in the Dock,
⌘Tab and the window switcher. Its normal MakiDesk window shortcuts remain
available while Notes is frontmost. It is a Markdown-first scratchpad that
keeps your work even when you never save it to a file.

- **The sidebar is the only list.** It shows every note with a search field.
  The current note has an accent tint and a left bar; a file with unsaved
  changes shows an orange dot that becomes the close × on hover.
- **The toolbar** has New, Open, Save, Save As, Format, Polish, Reveal, Close
  and Float. **Drafts** are written automatically; an external file is always a
  draft until you press `⌘S` (Save As is `⇧⌘S`). Close a note with × or `⌘W`:
  a draft goes to the Trash, an external file is left untouched, and a file
  with unsaved changes (or a missing file) asks first.
- **Find** `⌘F`, new `⌘T`, open `⌘O`, switch with `⌘1…9`, change the font with
  `⌘+` / `⌘−`. Arrange Notes like any other window with `⌃⌥` and the window
  shortcuts above; its size and position are remembered.
- **New notes start as Markdown.** The language popup can change the syntax at
  any time; opening a file still selects syntax from its extension. While a
  restored note's body loads, its editor and status stay blank until the text
  is ready.
- **Markdown without a model**: the Format button (or `⌘B` bold, `⌘I` italic,
  `⇧⌘K` code, `⌘K` link) wraps the selection or the word under the cursor and
  toggles it again. The menu adds bulleted, numbered and checkbox lists, quotes,
  indent/outdent, a code block closed with the note's own language, and a table
  whose columns are aligned on their content. Each command is one edit: `⌘Z`
  takes it back in one step.
- **AI rewriting**: the last section
  of the Format menu offers **Improve wording**, **Format as Markdown** and
  **Summarize** on the selection or the whole note. The **Polish** button runs
  a minimal proofread on the selected text or the whole Markdown document,
  preserving its structure and content as far as possible. Choose Apple
  Intelligence or local Ollama (`qwen3.5:4b` by default) in **Settings ▸ Panels
  ▸ Tools ▸ Notes rewriting**. With Ollama, note text is sent to
  `127.0.0.1:11434` only. The proposal streams into a
  preview with **Apply**, **Copy** and **Cancel**: nothing is written until
  Apply, and Apply is one `⌘Z` away. Structured rewrites are serialized by the
  editor.
- **Writing Tools** (macOS 26 and later) is the system's own, in the text's
  context menu: Proofread, Rewrite, Summarise and the rest. The note stays plain
  text, so the result is plain text; fenced code blocks are left alone; while the
  session runs the syntax colours and the automatic save wait, and the rewrite is
  a single `⌘Z` away. Nothing leaves the Mac and no prompt of ours is involved.
- **Languages**: Plain Text, Swift, JSON, Markdown, Shell, Python, JavaScript,
  TypeScript, HTML and CSS. The language popup in the status bar changes it. An unknown
  file opens as plain text, never as an error.
- **Old tabs**: tabs not used for 24 hours are marked in the sidebar. The trash
  button beside the Notes heading closes all old tabs; their notes and drafts
  stay in the list and can be opened again.
- **Float** releases a panel docked by an earlier version. Its window size and
  position are remembered.
- **External files** opened as drafts survive a restart and follow the file when it
  is renamed or moved within the same volume; if it cannot be found, the draft stays
  and is marked *Not available* / *file missing*.
- **Text sent to Notes** from OCR or the shelf arrives as a **new note** and
  opens the Notes app; the note you were editing is left untouched, and empty text
  creates nothing. The clipboard panel's paste fallback still goes at the
  cursor, and a note restored at launch waits for its body instead of being
  overwritten.
- **Nothing is saved by asking.** A draft is written a fraction of a second
  after you stop typing and at least every two seconds while you keep typing;
  it is also saved when the panel loses focus or closes. Each write is flushed
  to disk before it replaces the old copy. Closing a note waits until its text
  is loaded before moving the latest copy to the Trash, and a note whose file
  cannot be read stays in the list marked *Could not load note* instead of
  vanishing.
- Notes and drafts live in `~/Library/Application Support/MakiDesk/Note/`.
  The factory reset has a **Notes** tick that removes them.

## Checklist

`⌃⌥L` shows or hides a small card with the things you mean to do. It stays over
the other apps, in the corner chosen in **Settings ▸ Panels** (top right by
default), at the same distance from the edges as a tiled window — half the
**Gap** in Settings ▸ Windows — and at the opacity you set (30–100%). That
opacity is the **resting**
value: pointing at the card or typing in it brings it to 100% until the pointer
leaves, so it can stay faint in the corner and become readable the moment you
use it. If saved items exist, the card opens automatically when MakiDesk starts.

- When the card has keyboard focus, drag the grip at the top to move it; on
  release it snaps to the nearest supported position on the left, centre or
  right. Type an item and
  press Return; the add field
  appears only while the card has the keys, so the resting card keeps a single
  line of height. Click anywhere on the list to take the keys and open it. Click
  the circle to tick an item (its text gets a line through), drag the row itself
  to reorder it, and the ✕ on the row to delete it. When something is ticked,
  the trash appears in the add row and clears only the completed items. Items
  hold up to 200 characters and keep
  the line breaks you type; the list stops at 50.
- Double-click an item's text, or point at it and click the pencil, to edit it
  in place. Click the checkmark or leave the field to save; blank edits keep
  the previous text. Use an item's right-click menu to copy it with **Copy
  Item**, or copy the whole list with **Copy All Items**. Dragging a row onto
  another moves it to that slot, and the same moves are in the row's context
  menu and in the VoiceOver actions.
- Ticking does not take the keyboard from the app you are in: clicking the list
  does, and `Esc` closes the card (or hides it with `⌃⌥L`, the menu or the
  toolbar). The keys go back to the app you came from. The card is as big as its
  content — height follows the list — and nothing outside it is covered, so
  clicks on the app under it still reach the app.
- The card follows the **active display**, like the countdown card, the mini map,
  the switcher and the search box: it opens on the monitor of the last window
  focus or pointer move and moves there when that changes. The corner in
  **Settings ▸ Panels** is kept on whichever display is active.
- The mini-map keeps out of the card's way: when both belong in the same
  corner, the map appears below the card instead of on top of it.
- The items are written to `~/Library/Application Support/MakiDesk/checklist.json`
  after each change and come back on the next launch. Quitting without opening
  the card, or while its saved items are still loading, preserves the saved
  list. Changes made after loading are flushed on normal app exit, including
  intentionally deleting every item. A factory reset leaves
  them alone while the card's settings go back to their defaults. The card is
  left out of screenshots and recordings, and Reduce Transparency makes it
  solid.

## Timers

`⌃⌥T` or the **Timers** menu starts a countdown. The menu has 1, 5, 10 and 25
minutes one click away; the field takes anything else:

| Input | Means |
|---|---|
| `25` or `25m` | 25 minutes |
| `1h 30m`, `90s`, `2m 30s` | A length, with its unit or as words (`1 hour 30 minutes`) |
| `8:30` | The **next** half past eight — today if it is still ahead, tomorrow otherwise |
| `fino a 8:30`, `until 8:30` | The same, said out loud |

A colon always means a **time of day**: `1:30` is half past one at night, not
ninety minutes. A length written with a colon is refused instead of guessed.

The card also has an optional **label** — *Tea*, *Focus*, *Stand up* — which the
card and the menu show instead of the length. Leave it empty and the timer is
named after what it is (`25m`, `8:30`).
The input card has a visible **Start Timer** button; Return submits the same
entry.

- Several timers run at once, nearest first on the card. The **Timers** menu
  lists them by label with Pause/Resume and Delete; the remaining time is on the
  card, so the menu keeps still while it is open.
- The card sits in the corner chosen in **Settings ▸ Panels ▸ Timers**, on the
  same edge margin as a tiled window, above the other apps and clear of the
  checklist. It follows the active display (the last window focus or pointer
  move), like the checklist and the mini map. It is not clickable: bringing the
  pointer near makes it fade away, and it comes back once the pointer is well
  clear of it, so it never covers what you are reading. Pause, resume and delete
  from the timers menu.
- When a timer runs out it posts a notice that stays until you click it away,
  even if the card was hidden, and plays a system sound. The notice offers **5
  more minutes** as a one-click action. **Settings ▸ Panels ▸
  Timers** chooses the sound (Glass by default, *Try* to hear it) or turns it
  off; the Mac's own volume and mute still apply.
- The count is read from the deadline, not from a count of ticks: sleeping,
  changing the hour or the time zone cannot make it drift, and a timer whose
  time passed while the Mac slept is over when it wakes.
- Timers survive a quit and a crash. They are kept in
  `~/Library/Application Support/MakiDesk/timers.json` as absolute deadlines: a
  running one carries on at the next launch with what is actually left — the
  time MakiDesk was closed is already subtracted — a paused one comes back
  paused with the same remainder, and one that ran out while the app was closed
  is announced once, with the moment it was due, so it is never silently lost.
  Deleting the last timer removes the file.

## Opening applications

The applications are in the **search palette** (`⌥Space`), in the shelf under
the field. There is no separate launcher window: the switcher already knows the
installed applications, and one panel with one key is easier to remember.

- The shelf starts on an empty field and shows the applications opened most
  recently from here, then the rest of the installed ones in alphabetical order.
- Typing matches the **name first** (exact, then prefix, then a word), then the
  executable and the bundle id; recent use breaks ties inside a match of the same
  quality, so it never lifts a worse match over a better one.
- `↑`/`↓` walk the shelf and the window grid as one column, **Return** opens (or
  brings an already running app forward), **`⌘`Return** asks for a **new
  instance**, `Esc` closes. A click on a row opens it without another key.
- The scan covers `/Applications`, `/System/Applications` and `~/Applications`
  and runs off the main thread; no Accessibility or Screen Recording is needed.
- Applications that only allow one instance ignore `⌘`Return and simply come to
  the front. What is remembered is only the order of that empty field: one entry
  per app, the 80 most recent.

## Command box

`⌃⌥R` (or **Run a Command…** in the menu) opens a field where a command is
written in words. It is the menu and the shortcuts, typed:

| What you type | What it does |
|---|---|
| `tile left`, `tile right`, `tile top`, `tile bottom` | The front window on that half |
| `tile top left`, `tile bottom right`, … | The four quarters |
| `center`, `golden`, `full screen`, `minimize` | The same actions as the keys |
| `layout grid` / `spiral` / `suggested` / `content` | Lay out every window in view |
| `group 3`, `add group 3` | Recall a group, or put the front window in it |
| `leave group`, `everything back`, `undo`, `focus selection` | The focus commands |
| `notes`, `clipboard`, `qr code`, `shelf`, `switcher`, `search`, `checklist` | Open a panel |
| `settings`, `shortcuts`, `screenshots`, `screenshot`, `capture window`, `capture screen`, `record`, `ocr`, `measure`, `colour` | The app commands |
| `minimap`, `focus border`, `focus dim`, `peek`, `clear peek` | Presentation |
| `utility bar`, `bar show`, `bar hide`, `bar pin` | Open, close or pin the utility bar |
| `terminal`, `terminal quake` | Open the terminal or toggle its quake panel |
| `timer 25m`, `timer 8:30` | Start a timer with the same syntax as the timer field |
| `dismiss notices` | Take every notice away |

- The list under the field filters as you type; `↑`/`↓` choose, **Tab** completes
  the phrase (and leaves a space for its argument), **Return** runs, `Esc` closes.
  A click on a row with no argument runs it at once; one that needs an argument
  completes the field instead.
- A phrase that takes no argument refuses one, and a wrong argument says what was
  expected: the box stays open with the reason instead of running something else.
- Every row is one of the commands already in the menu, so the two cannot drift.
- A command acts on the app you were in, not on the box: it closes first, gives
  the keys back and only then runs, so `tile right` moves the window the
  shortcut would have moved. That is also why nothing happens while the field is
  still open.
- The box used to be on `⌃Space`, which macOS gives to the input source when
  more than one language is enabled; it moved to `⌃⌥R` so it cannot be taken.

## Utility bar

A strip of commands and figures that comes down from the menu bar when you need
it, and leaves no room behind.

- **Opening it.** Rest the pointer on the menu bar for a quarter of a second.
  The whole menu bar is the trigger — fling the pointer to the top edge and it
  is already inside — and the bar drops down just below it. On a display without
  a menu bar the top edge works the same way. It stays while the pointer is on
  the bar or on the menu bar, and retreats when the pointer leaves or you click
  elsewhere. `⌃⌥B` opens it
  from the keyboard, and the same key closes it. The menu bar's **Utility Bar**
  item does the same, and the command box has `utility bar`, `bar show`,
  `bar hide` and `bar pin`.
- **What is on it.** Three taller rows have separate categories: **Panels**
  (Notes, Clipboard, Shelf, Checklist and Timer), **Apps** (Command box,
  Terminal, Quake, Docker and Browser), **Capture & tools** (Screenshot, text
  from screen, colour, measure, locate pointer and Ports), then **Quick toggles**
  and **System**. Focus border, focus dim, mini map, pointer effects, click
  ripple and keyboard sounds show their on state in the accent. Disk, CPU and
  window counts remain informational. The Timer button carries the nearest
  running countdown as a badge. A click runs the same action as its shortcut or
  Settings toggle.
- **The pin.** The pin on the right keeps the bar open. It lasts for the session:
  quitting MakiDesk clears it, and so does clicking it again. A pinned bar ignores
  clicks elsewhere and display changes — close it with the pin, `⌃⌥B` or the menu.
  The bar still takes no space from windows — it is drawn over the top of the
  screen, never reserved.
- **How it is drawn.** With the **System** theme the bar borrows the system
  material — Liquid Glass on macOS 26 and later — so it follows the desktop
  underneath. Every custom palette keeps its own solid colour. **Reduce
  Transparency** always gives a solid bar, and **Increase Contrast** strengthens
  its edge.
- **From the keyboard.** `⌃⌥B` gives the bar the keyboard and draws a
  selection; `←`/`→` move along the row, `↑`/`↓` move between the rows of the
  bar, **Return** runs the choice, and **Esc** closes and gives the keyboard
  back.
- **When it does not fit.** Narrow displays show icons only; the words appear on
  wide ones, or when Settings says so. Anything that does not fit moves under
  the chevron, whose menu opens just below it. Untick the buttons you never use
  and everything fits.
- **Settings ▸ Panels ▸ Utility bar** turns the pointer reveal off, sets the
  height (156–220 pt, 176 by default), chooses whether the labels follow the
  display, are always shown or never shown, and lists every button with a tick.
  Each button has `↑`/`↓` arrows to move it within its zone and a name field to
  rename it; an empty name restores the original. The pin and the Settings
  button always stay; the chevron appears when something does not fit. Buttons
  and symbols are larger and grow with the height, so the extra space improves
  hit targets. With the reveal off, only `⌃⌥B`, the menu and the command box
  open it. The first time the bar appears it shows a short hint once, explaining
  how to open it and that `⌃⌥B` toggles it. Buttons have a light resting plate,
  and the toggles show their state with a filled dot when on and an empty dot
  when off, so the state reads without colour.
- **The buttons file.** Visibility and order also live in
  `~/Library/Application Support/MakiDesk/utility-bar.json`: each entry names a
  button id, says whether it is shown, and may set its own `title` and `symbol`.
  Order applies inside a zone — the three zones keep their places — unknown ids
  are ignored, and a new button appears on its own after an update. Edit it by
  hand and the bar reads it the next time it appears, or use **Reveal buttons
  file…** in Settings. A file that cannot be read is set aside as
  `utility-bar.json.bak` and the default buttons are used; one written by a newer
  MakiDesk is shown read-only. A factory reset deletes the file.
- The bar is left out of screenshots and recordings, takes no Accessibility
  permission of its own, and does nothing while it is hidden: the pointer is
  sampled only while the feature is on.

## Terminal

A real terminal lives beside MakiDesk rather than inside it. `⌃⌥O`, or **Terminal**
in the menu bar's menu, launches the embedded **MakiDesk Terminal** helper and
brings its window forward. The helper is a separate app: quitting MakiDesk leaves
it running, so its shells keep working.

- **Workspaces.** The sidebar lists them. **+** adds one, **−** closes the
  selected one, and the last one cannot be closed. `⌘T` adds a workspace too.
  Drag the divider to choose the sidebar width.
  The row currently on screen has an accent bar and a brighter title; a
  workspace with more than one pane shows how many at its right. Drag a row to
  reorder, or use `⌃⌘↑` / `⌃⌘↓`; the order is saved with the layout and the
  selected shell stays selected. `⌘1`…`⌘9` select a workspace
  directly, and `⌃⌘←` / `⌃⌘→` step to the previous or next one, wrapping at
  the ends. **Workspace ▸ Rename Workspace…** sets a saved custom title that
  takes precedence over titles reported by the shell. **Workspace ▸ Move Focused
  Pane to New Workspace** detaches the focused terminal from a multi-pane
  workspace while keeping its shell alive.
  Both the workspace and Git sidebars have draggable dividers; their widths are
  remembered when the helper reopens.
- **Splits.** `⌘D` splits the focused pane side by side, `⇧⌘D` stacks a second
  one; `⌘W` closes the focused pane, or the whole workspace when it holds a
  single terminal, and hides the window when it is also the last workspace.
  `⇧⌘W` closes the workspace. Closing a pane or workspace with a running
  command asks first (SSH and tmux count as running); Cancel is the default.
  Every pane is a real shell
  with its own scrollback, copy/paste, links and Option-as-Meta. `⌘⌥←`, `⌘⌥→`,
  `⌘⌥↑` and `⌘⌥↓` move the focus between panes; at an edge the shortcut beeps.
  `⇧⌘↩` fills the workspace with the focused pane and the same shortcut restores
  the splits; `⌃⌘E` puts every divider back in the middle. A zoom is saved with
  the workspace.
- **Restore.** Workspace titles, split trees, the selection, each pane's last
  directory and a pane's command (an SSH session, for instance) are saved in
  `~/Library/Application Support/MakiDesk/Terminal/workspaces.json` and restored
  on the next launch. The main window reopens at its last size and position,
  and both sidebar widths are restored from `Terminal/window.json`, when
  enough of the frame still meets a display; otherwise it is centered. When
  tmux is installed, each pane runs in its own
  stable tmux session; quitting or crashing the helper detaches the UI, and the
  next launch reattaches to the same processes and screen. Saved workspaces are
  migrated to tmux on launch. If a crash happens before the layout write, the
  helper also discovers and restores managed tmux sessions missing from the
  saved layout. Without tmux, shells still relaunch from their
  saved directory and command, but live process state cannot be recovered.
  Other tmux sessions are detected at startup; Terminal offers to add any
  session that is not already represented by a workspace.
  Scrollback for ordinary shells is not saved; tmux retains its own history.
- **Quake.** `⌃⌥Q` drops a scratch terminal from the top of the screen; the
  same key hides it. It appears on the display under the pointer, spans that
  display's visible frame and leaves the menu bar and Dock alone. It is a
  separate session, not part of the saved workspace layout, and it stays alive
  while hidden. MakiDesk's window switcher leaves the quake panel out, since it
  is toggled with its own shortcut; the helper's main window is still listed
  there.
- **Closing and quitting.** The red close button hides the window; it does
  not close the app or the shells. Running commands keep going, the Dock icon
  disappears, and `⌃⌥O` brings the same window and sessions back. Quitting
  **MakiDesk Terminal** (`⌘Q`) asks for confirmation. Tmux-backed panes detach
  and keep running; panes without tmux end with the helper.
- **Hidden means not drawn.** Workspaces you are not looking at, a hidden
  quake, a minimized window or an app that macOS has hidden stop rendering;
  their shells keep running and consuming output, and drawing resumes when they
  come back.
- **While a helper is in front.** MakiDesk suspends its panel and second-level
  shortcuts, so Terminal, Docker, Browser or Notes receives them.
  `⌃⌥O`, `⌃⌥Q`, `⌃⌥E`, `⌃⌥N` and `⌃⌥W` stay active, so the helpers remain
  reachable. With **Settings ▸ Terminal ▸ Keep MakiDesk window shortcuts while
  a helper is in front** on (the default), the
  `⌃⌥` window rows stay active too: `⌃⌥←`/`→`/`↑`/`↓` and the other Window
  commands still arrange the helper window. Each helper appears in the Dock and in
  ⌘Tab while its window is open.
- **Window list and search.** The standard **Window** menu lists open helper
  windows. MakiDesk's searchable window palette (`⌥Space`) also includes each
  visible helper window; search by its title or app name.
- **Clear.** `⌘K` (**Edit ▸ Clear**) clears the focused pane's screen and
  scrollback, including the tmux history of a tmux-backed pane. While a
  full-screen program (an editor, a pager) or tmux copy mode is showing, it
  does nothing.
- **Find in the scrollback.** `⌘F` opens a find bar over the focused pane, or
  puts the keyboard back in it. Typing searches as you go and the bar reports
  the matches (`3 of 17`, or `No results`); `Return` or `⌘G` moves to the next
  match, `⇧Return` or `⇧⌘G` to the previous one, and `Esc` closes the bar and
  gives the keyboard back to the shell. The search covers Ghostty's scrollback
  and is not saved; each pane remembers its last query while the helper runs.
- **Images on the clipboard.** When the clipboard holds an image and no text,
  `⌘V` writes it as a PNG under
  `~/Library/Application Support/MakiDesk/Terminal/pasted-images/` and types
  its quoted path at the cursor — ready for an agent or a command that takes a
  file. Files older than a week or beyond the newest 100 are removed when the
  helper starts and after each paste; nothing leaves the Mac.
- **VoiceOver and dictation.** The focused pane is an accessibility text area:
  its value is the text on the active screen, with selected text and its range,
  so VoiceOver can read the terminal while you move through it. A dictation or
  accessibility tool that writes text inserts at the shell's cursor — one line
  is typed, a multi-line value goes through the paste path as one block, and a
  trailing newline presses Return. The value is a short cached snapshot and is
  refreshed after an insertion.
- **Links.** Plain URLs are recognized: hold `⌘` while hovering to see the
  underline and the pointing hand, then `⌘`-click to open one in the default
  app. OSC 8 hyperlinks behave the same way; file paths are not turned into
  links.
- **Notifications and attention.** A desktop notification sent by a program in
  the shell (OSC 9/777) appears as a MakiDesk notice, with the terminal's icon,
  instead of a bare system alert. The workspace also gets a dot in the sidebar;
  selecting it, or bringing the window back, clears the dot. A command that
  fails or runs for two seconds or more leaves the same dot when the shell
  reports command boundaries (OSC 133). A terminal bell beeps; if the workspace that
  rang is not in front, it gets the dot too. If MakiDesk is
  not running, the HUD notice is simply skipped.
- **Agent status.** The helper ships a tiny `makidesk` CLI, exposed as
  `$MAKIDESK_CLI` (a stable link at
  `~/Library/Application Support/MakiDesk/Terminal/bin/makidesk`). A hook or
  script can run `"$MAKIDESK_CLI" status working`,
  `… waiting --title "Needs input"` or `… done`; the workspace id comes from
  `MAKIDESK_WORKSPACE_ID`. The sidebar shows a blue dot while working, orange
  while waiting and green when done; selecting the workspace clears the green
  one. Nothing is written to disk. **After updating MakiDesk, quit the terminal
  helper (⌘Q) and reopen it**: a helper that was already running keeps its old
  environment, and an existing pane does not gain the new variables.
- **Automatic agent hooks.** **Settings ▸ Terminal ▸ Agents** switches on
  lifecycle hooks for **Claude Code** and **Codex**: a submitted prompt marks
  the workspace as working, a permission or input prompt as waiting, and a
  finished turn, an interruption or a closed session as done. It is off until
  you turn it on, and turning it on merges a few small handlers into that agent's
  own settings — `~/.claude/settings.json` or `~/.codex/hooks.json` — leaving
  the rest of the file alone and keeping a one-time copy as the file name plus
  `.makidesk-backup`. Turning it off removes only the handlers that call
  `makidesk hook`. From a pane the same thing is
  `"$MAKIDESK_CLI" hooks status|install|uninstall [--agent claude|codex]`.
  Codex asks you to review and trust new hooks once with `/hooks` before they
  run. It also reads inline `[hooks]` tables from `config.toml`: MakiDesk only
  writes `hooks.json` and leaves that file untouched, so an existing inline set
  stays and Codex warns that the layer has both forms. The hooks stay quiet
  outside a MakiDesk pane: a session that did not inherit `MAKIDESK_WORKSPACE_ID` (started elsewhere, or a tmux server started
  before the pane) reports nothing rather than failing. Agents read hooks when
  a session starts, so a session that was already open may need a restart before
  its dot moves.
- **tmux.** When tmux is installed, ordinary workspaces, split panes, SSH and
  Docker terminals each use a stable per-pane session automatically on
  MakiDesk's dedicated tmux server. It survives helper crashes and `⌘Q`;
  reopening attaches to the existing session and does not rerun its command if
  the session is missing. Closing a pane or workspace detaches it and leaves
  the session running. To stop it, choose **End Focused tmux Session…** from
  the sidebar's **+** menu. **New tmux Session** remains available there for a
  named managed session. Sessions attached explicitly from the tmux list remain
  on your default server. Their saved session and server identity is checked
  before reconnecting; if it no longer matches, the pane asks you to select the
  session again. MakiDesk keeps up to 10,000 lines per managed tmux
  session. The shell also receives
  `MAKIDESK_TERMINAL=1` and `MAKIDESK_WORKSPACE_ID`. The item is disabled and
  says so when tmux is not installed (`brew install tmux`).
- **tmux sessions and Git changes.** Each workspace row labels its focused
  pane as `MUX` or `SH`. The **+** menu lists tmux sessions not already in a
  workspace and can attach one as a new workspace, including a session already
  attached in another terminal. Sessions with clients show their attached
  count. **MakiDesk tmux Sessions…** lists sessions on the dedicated server and
  shows their attached-client count. Choose **Reconnect…** to open another
  workspace, **Detach MakiDesk client** to close this helper's pane while
  leaving the session alive, or **End Session…** to stop its processes after
  confirmation. An empty list is reported separately from a tmux error. Use the
  connected-nodes button in the workspace sidebar to show or hide Git changes for the focused pane. The
  panel shows changed and untracked paths in an expandable file tree, refreshes every
  five seconds while open, and uses the live tmux pane directory when available.
  It follows the Terminal theme; drag its divider to resize it. Added and
  untracked files are green, modified or renamed files are yellow, and deleted
  files are red. The helper remembers whether it was open on the previous run;
  outside a Git repository it stays open and explains that the focused
  directory is not a repository.
  **Settings ▸ Terminal ▸ Show tmux status bar**
  sets the global status option on the dedicated MakiDesk server and applies it
  to its current sessions; future managed sessions inherit it. Other clients
  attached to those sessions see the same status line. Sessions explicitly
  attached from your default server keep their existing status settings.
- **SSH profiles.** Add them in **Settings ▸ Terminal ▸ SSH profiles** (name,
  host, user, port, optional key, remote command, agent forwarding), then pick
  **New SSH: …** from the sidebar's **+** menu. The pane runs `ssh` with those
  arguments; passwords are never stored, and keys and `known_hosts` remain
  ssh's own. The command is saved with the layout, so a restored pane tries to
  reconnect.
- **MakiDesk menu.** While the helper is in front, its own menu bar has
  **Open MakiDesk** and **Terminal Settings…**. The second opens Settings ▸
  Terminal directly, or offers to launch MakiDesk when it is not running.
  **New Note in MakiDesk** (`⌘N`) opens MakiDesk Notes. The gear button
  below the workspace list opens Terminal settings.
- **Agent status.** The selected workspace's sidebar footer shows the latest
  agent state and optional status label. Workspace rows retain their coloured
  status marker. When a hook first reports **waiting**, MakiDesk shows a notice;
  clicking **Focus Terminal** opens the owning workspace. Clicking the same
  action on a terminal notification opens its workspace and pane.
- **AI account usage.** The compact sidebar card shows Codex quota windows,
  reset times and available token/credit metrics, plus this month's GitHub
  Copilot premium requests and AI credits. Copilot reporting uses the local
  authenticated `gh` CLI and requires user-level billing access; organization
  managed usage is not included in this user-level report. The card is shared across
  workspaces. Use its refresh button for an immediate update; while Terminal
  is visible it refreshes about every five minutes. The last update time stays
  visible, and failed refreshes mark the values as possibly stale.
- **Split titles.** The selected pane controls the workspace tab and window
  title. Titles emitted by background split panes do not replace it.
- **Split proportions.** Divider positions are saved with the workspace as
  they change and restored when Terminal reopens. The split layout preserves
  those proportions when its content area is resized.
- **Settings ▸ Terminal.** Font family and size, the cursor shape and blink,
  the scrollback size per pane, copying selected text, hiding the pointer while
  typing, the shell command (empty starts your login shell), the quake height
  (30–60% of the screen), the SSH profiles, the opt-in agent hooks and the
  MakiDesk tmux status bar visibility. Options
  are grouped under Appearance, Behavior and Window; SSH port entries validate
  the 1–65535 range. The terminal, its sidebar and its title bar follow the
  MakiDesk theme, and a change reaches the helper without a restart; a new
  scrollback size applies to panes created afterwards. Each theme brings its
  own sixteen ANSI colours;
  the named MakiDesk themes reuse the palette they were drawn from (Plum is
  Dracula, Arctic is Nord, Midnight is Tokyo Night, Caramel is Gruvbox,
  Graphite is One Dark).
- **Not there yet.** tabs inside a pane, hooks for agents other than Claude Code
  and Codex, and a verified IME.

The helper is embedded when the app is bundled (`task bundle`); a development
`swift run` looks for `dist/MakiDeskTerminal.app`. If it is missing, the shortcut
says so in a notice instead of failing silently.

## Homebrew

**Homebrew** in the menu bar opens **MakiDesk Homebrew**, a separate native
window for formulae and casks. It lists installed formulae and casks, marks
outdated packages, and exposes explicit upgrade and uninstall actions.

- **Unused analysis** ranks leaf formulae from shell-history timestamps and
  binary access times. The label distinguishes measured history data from
  estimated access-time data. APFS access time is not a reliable usage log:
  usage analysis is a hint, not proof that a package is safe to remove.
  Select a candidate to see the last estimated or measured use, the reasons
  behind the score, installation and package details, exposed binaries and
  caveats. The details pane links to the project's official page or to its
  Formulae page on formulae.brew.sh.
- **Maintenance** offers cleanup of old downloads and cached versions,
  autoremove for unused dependencies, and a **Brewfile** backup. Every
  uninstall, cleanup and removal action requires confirmation. A change to
  installed software (upgrade, uninstall, cleanup, autoremove) is not cut short
  by a short time limit: it may take many minutes, and the helper stops it only
  after an hour. If it does stop, Homebrew may be part way through a change; run
  `brew doctor` before retrying.
- The helper never runs `sudo`, never enables Homebrew analytics or automatic
  updates, and does not collect or send the package inventory.

## Docker

`⌃⌥E`, or **Docker** in the menu bar's menu, opens **MakiDesk Docker**, a native
window over the Docker CLI. Its **Window** menu offers the normal window
management commands and lists the open Docker window. It is a client, not a container engine: Docker
Desktop, OrbStack, colima or Docker Engine must already be installed and
reachable through the usual `docker` command. Each resource section has its
own search field beside that section's filters and actions. Searches for
containers, images, volumes and networks stay independent when switching
sections; **Cleanup** has no search field.

- **Close and quit.** `⌘W` hides the Docker window and leaves the helper
  running for the next open. `⌘Q` quits MakiDesk Docker; if a Docker action is
  still running, it asks before quitting and then stops the docker process.
- **Cancel an action.** While an action runs, the window header shows its name
  and a **Cancel** button that stops the docker command. Only one action runs
  at a time. Long error output (for example a failed build) is shortened to its
  last lines.

- **Containers.** The list groups containers by Compose project and puts
  containers without a project under **Standalone**. A Compose group opens the
  first time it appears, including projects started while the window is open;
  close it with its chevron and it stays closed until reopened. Its containers
  are indented under it. Within a Compose group the project prefix is omitted
  from container names and rows sort by the displayed name. A selection follows
  a container that is recreated (for example by `docker compose up --force-recreate`),
  matched by container name, so it stays selected under its new ID. **Sort by**
  changes the order within each group by name, state, CPU or memory. **Filter**
  narrows the list by container state, health-check status and Compose/Standalone
  source; the default state filter follows **Show stopped containers** in Settings.
  Containers without a Compose project appear directly in the list, with no
  group header. The group menu stops the project's running containers by ID,
  even when its Compose files are missing. Starting, restarting or deleting a
  project requires its Compose files. Deleting it removes its containers and
  networks but keeps volumes. Deleting a container stops it first if needed
  and then removes it. Both delete actions always ask for confirmation. A
  container row has its state, image, ports
  and health; the context menu starts, stops, restarts, pauses, kills or
  deletes it, copies its ID or opens a terminal. Select multiple rows with
  Command-click or Shift-click to start, stop or delete them together. The
  detail actions also copy files to and from the container, and copy a
  `docker run` command reconstructed from inspect data. That command includes
  environment variables, so copying it asks first when secrets are present.
  **Start project** creates
  missing containers and starts the services represented by that group,
  including profile-gated services when their service names are available;
  **Restart project** uses Docker's supported timeout option. The detail
  pane has **Overview**, **Logs**, **Stats**, **Processes** and **Inspect**. The
  detail title uses the same Compose-prefix-free name as the container list.
  Stats adds a
  rolling CPU and memory percentage chart for the samples collected while the
  tab is visible; the cards also show network I/O, block I/O and PID count. The container list
  shows live CPU and memory readings while its window is visible, with Start,
  Stop or Resume controls on each row. Primary Start, Stop, Restart and Terminal
  actions show icons beside their labels. **Overview** shows the configured
  entrypoint and command, plus environment variables in a Name/Value table
  sorted by key. The environment values are visible in the Overview and may
  contain secrets.
  **Processes** shows PID, parent PID, user, state, CPU, memory, elapsed time
  and command from Docker's `top` command. It polls every five seconds while
  the tab is visible and the container is running. **Refresh** requests an
  immediate update. If the daemon fails, the last process list stays visible
  and is marked with its last successful time. The short process columns are
  sized for their expected values; the command column takes the remaining room.
  Containers with an unhealthy check, restarting, dead or unknown state appear
  in a **Needs attention** summary above the list, except unhealthy containers
  in a Compose group where every container is stopped. Selecting one clears the
  filters and opens that container's details. A stopped container is not
  labelled unexpected because MakiDesk does not track whether its stop was
  intentional.
  Inspect colours JSON keys, strings, numbers and literals to make the document
  easier to scan. Running containers are never removed by a prune.
- **Images, volumes, networks.** Each section lists the resource with the size,
  usage and Compose project where available. Image **Size** is Docker's
  cumulative image size; image details show **Unique size** separately for
  the portion attributed only to that image. Click any column header to sort
  ascending or descending; sizes and container counts sort numerically. The lists follow the MakiDesk
  theme, including their headers. Remove asks first, and a resource
  still in use is left alone. Network and volume details show who is connected.
  The Images section can pull, build, tag, push and save image archives. Pull
  and push use the credentials already configured for the selected Docker
  context. A built image uses a selected folder as its Docker build context.
  In the container **Overview**, **Open image on…** opens the image's repository
  page in the default browser when the registry can be inferred. Docker Hub,
  GitHub Container Registry and Quay have known page formats; other named
  registries use a best-effort host/repository URL. Local and digest-only image
  references do not show this link.
  Volumes and bridge networks can be created; networks can connect or disconnect
  containers from their context and detail actions. The container overview lists
  published ports and provides browser links for common HTTP/HTTPS ports; other
  TCP/UDP mappings remain informational. The copied `docker run` command
  includes the inspected ports, environment, mounts and restart policy, but
  does not reproduce every daemon option such as resource limits or custom
  network aliases.
- **Logs and stats.** Logs stream with `docker logs --follow`, render ANSI
  terminal colors and bold text, and keep escape codes out of the display;
  **Follow** and
  **Timestamps** restart the stream; timestamps, clear and restart are grouped
  under the log actions menu. The field filters the lines already received, and
  the buffer is bounded (20,000 lines by default) so a chatty container cannot
  grow memory without limit. **Stats** polls only while the tab is visible and
  the container is running; after a transient failure it labels the retained
  values as the last sample. Container inventory keeps the last complete
  refresh time when a later refresh fails, so retained lists are identified as
  potentially stale. A refresh requested during an active read, including an
  automatic refresh, runs once after that read finishes; repeated requests
  coalesce.
- **Terminal.** **Terminal** opens a workspace in **MakiDesk Terminal** running
  `docker exec -it <container> <shell>`. The shell defaults to `sh` and can be
  changed in the Docker window's settings. MakiDesk must be running to relay the
  request; if it is not, the window offers to copy the command instead. The
  terminal workspace is saved like any other terminal session.
- **Cleanup.** Each resource card offers **Prune** and **Prune all**. Every
  scope asks for confirmation first; the dialog lists what it removes, with
  counts and estimated sizes per resource type, and the estimated reclaimable
  total. While a prune runs the buttons are disabled and the Cleanup header
  shows a progress indicator with the action name. When it finishes, the
  header shows Docker's reclaimed-space result. The right-hand detail pane shows
  the per-scope breakdown and the resource lists for both scopes. Standard image prune
  removes dangling images; **Prune all** also removes other images unused by
  containers. Standard volume prune removes unused anonymous volumes; **Prune
  all** also removes unused named volumes, whose data cannot be recovered.
  Standard prune never removes volumes. Build cache follows the same dangling
  versus all unused distinction, though Docker does not expose the exact
  dangling cache records in its inventory.
  Docker has no dry-run, so estimates may differ from the actual reclaimed size.
  Container and network prune have the same scope in both buttons because
  Docker provides no broader per-resource prune option. The main Cleanup column
  keeps the disk summary (with separate reclaimable estimates for **Prune** and
  **Prune all**) and aggregate actions below the per-resource cards, which retain their own
  scoped buttons.
- **Contexts and permissions.** The current Docker context is shown in the
  sidebar and can be changed for this window from the toolbar without running
  `docker context use`. A remote context is marked; every destructive
  confirmation names the context and the host. The app needs no new TCC
  permission: it reads the Docker socket through the CLI with your user
  account, and never opens a network server of its own.
- **Docker missing or stopped.** The window stays open and explains the problem,
  with **Retry**, **Open Docker Desktop** when it is installed, and a **Choose
  the docker executable** field in settings. A development `swift run` looks
  for `dist/MakiDeskDocker.app`; the bundled app carries the helper in
  `Contents/Applications/`.
- **Settings.** Refresh interval, stats interval, default shell, confirmation
  of destructive actions, showing stopped containers, log tail and buffer, the
  Docker executable and the context. The window frame and settings stay local;
  filters and column choices are not persisted yet. The theme follows the
  MakiDesk palette.

The helper is embedded when the app is bundled (`task bundle`). To try it
alone, run `task docker:run`.

## Browser

`⌃⌥W`, or **Browser** in the menu bar's menu, opens **MakiDesk Browser**, a
separate WebKit app bundled inside MakiDesk. It is a real regular app: it has
its own Dock/⌘Tab identity, its window is listed by MakiDesk's window switcher
and can be tiled or grouped like Terminal and Docker, and closing it quits the
browser without touching MakiDesk.

- **Window list and keyboard sizing.** The **Window** menu lists open browser
  windows and provides standard minimize, zoom and bring-to-front commands.
  MakiDesk's `⌃⌥` window shortcuts can arrange or resize the browser window when
  **Keep MakiDesk window shortcuts while a helper is in front** is enabled in
  Terminal settings. MakiDesk's searchable window palette (`⌥Space`) matches
  visible browser windows by title or app name.
- **Appearance.** The browser chrome follows the palette selected in MakiDesk,
  including its background and accent; changes apply while the browser is open.
  The **System** palette follows macOS appearance. Web pages keep their own
  colors and styles.
- **Left column.** A narrow vertical rail holds the browser icons: back,
  forward, reload/stop, address, copy URL, open in another browser, downloads,
  new tab, pin, summary, blocker and settings.
  The resizable column beside it holds the tabs. The compact button reduces it
  to favicons only, with 34-point favicon tiles matching the toolbar buttons,
  centered with the same 7-point side inset as the icon rail. Both columns have
  8 points of space above their first item.
  A new tab selects itself, shows an empty web view and opens the address
  overlay prefilled with the configured default page. The window position and
  size, tab-sidebar width, compact mode and browser feature switches are
  restored when the browser reopens; the expanded sidebar width is retained
  while compact mode is active.
- **Open in another browser.** The app icon beside Copy URL opens a chooser for
  installed apps that handle the current web address. Selecting one passes it
  the current URL; the page is not loaded with that app until you choose it.
- **Downloads.** WebKit downloads, including links marked for download and file
  responses, appear in **Downloads** on the left rail and save automatically
  in `~/Downloads`. If a name already exists, MakiDesk adds a number instead of
  replacing the file. The manager shows download progress, completion and
  errors, with **Cancel** for active downloads; completed files can be opened or
  revealed in Finder. **Clear Completed** removes finished items from the
  session list without deleting their files. The list is kept for the current
  browser session.
- **Vertical tabs.** Tabs are ordered by the last time they were used (most
  recent first). Each row shows the favicon, the title and the time since the
  last use, rounded to five minutes. The row background is tinted with the
  favicon's dominant colour; a missing or unreadable favicon falls back to a
  stable colour for the domain. The title and favicon follow the active page as
  it changes site or route. Sections: **Pinned**, **Active**, **Old**.
- **24 and 48 hours.** A tab with no use for 24 hours moves from Active to Old;
  after 48 hours it is closed and forgotten. Pinned tabs never expire and stay
  at the top, still ordered by use; they are also protected from manual close
  actions until unpinned. Activating an Old tab brings it back to Active. The
  clock is deliberately loose: one timer checks every five minutes, with a
  60-second tolerance, so automatic closing can be about six minutes late
  rather than waking the app continuously. Expired tabs are also removed when
  the browser starts, and wake or clock changes trigger an immediate check.
  Switching tabs, typing, clicking or scrolling in the page
  counts as use; the timestamp is written at most once a minute. Use the trash
  button in the icon rail to close every tab in Old at once; MakiDesk asks for
  confirmation and keeps pinned tabs.
- **Pin.** Pin or unpin a tab from its context menu or with `⇧⌘P`. Unpinning a
  tab that is already older than 48 hours closes it on the next check. While
  pinned, the close button is hidden and **Close Tab** is disabled in the menu;
  unpin it first to close it manually.
- **Private tab.** Choose **New Private Tab** from the plus button's menu or
  press `⌥⌘T`. Private tabs use a temporary WebKit data store, do not add
  entries to address history and are omitted from saved tabs when the browser
  closes. Their private browsing session stays available while the tab remains
  open, including after its web process restarts. Close the tab to discard its
  cookies and site data.
- **Reader mode.** Select the page-with-text button in the left rail on a
  finished page to show its readable article text in a clean, adjustable-size
  view. **Summarize** hands the page to the existing summary panel; the reader
  scores likely article containers and removes common navigation, ads, cookie
  notices, comments, recommendations and sharing controls. Extraction is
  heuristic, so unusual site layouts may still contain noise or omit text. The
  visible text is extracted locally and is not saved.
- **Website data.** A tab's context menu offers **Clear Website Data…** for
  that site's cookies and storage in its current session. Confirming may sign
  you out and reloads open tabs for the same site.
- **Address bar.** There is no permanent address bar and no bar above the web
  view. `⌘L` or the link icon opens the overlay over the page; it closes with
  Esc and returns the keyboard to the page. Return navigates. Typing shows
  local history and matching open tabs; an address-like input also offers a
  direct visit, while every query offers a search action for the configured
  engine. ↑/↓ cycle through the suggestions while the text field keeps focus;
  Return opens the selection and `⌘Return` opens it in a new tab. Typing does
  not send partial queries to a search provider. A value that is not an address
  is searched with the configured engine (Google by default, DuckDuckGo or Bing
  in settings). The shield in the
  overlay toggles the blocker for the site.
- **Find in Page.** `⌘F` or the magnifying-glass icon opens the find panel.
  The panel shows the number of matches and highlights and scrolls to the
  current match in the active page; use the
  arrows (or `⌘G` / `⇧⌘G`) to move between matches. Search wraps at the start
  or end of the page, and Esc closes the panel and returns focus to the page.
- **Copy URL.** The copy icon in the left rail or a tab's context menu copies
  that page address to the macOS clipboard and briefly confirms the copy. The
  rail icon is disabled for an empty tab.
- **New tab.** The address panel opens over a dimmed page. A new empty tab
  keeps the panel open until an address or search is submitted; Esc and clicks
  outside cannot leave an empty web view. Once the tab has a page, the panel
  closes normally.
- **Settings.** The gear opens the browser's own settings: default page,
  search engine, blocker by default, on-device summaries and a button to ask
  macOS to make MakiDesk Browser the default for HTTP and HTTPS links. macOS
  may ask you to confirm. When a link arrives from another app, a chooser lets
  you open it in MakiDesk Browser, choose another installed app that handles
  web links, or cancel. MakiDesk Browser uses an app-sized icon like the other
  choices; other apps appear in a three-column grid, ordered by recent use.
  Successful choices are remembered across
  launches. The choice applies to that link; cookies and login sessions are not
  transferred. The default page is prefilled, not loaded automatically.
- **Web Inspector.** The `{}` button in the icon rail enables or disables
  inspection for the current tab. Then select that page in Safari's **Develop**
  menu. The Settings option **Allow Safari Web Inspector** sets the default for
  all tabs; per-tab button choices override it. Inspection is off by default.
- **Window placement.** MakiDesk Browser remembers its last window size,
  position and display, and restores them when reopened. If that display is no
  longer available, it opens centered on an available display.
- **Navigation.** The icon rail has back, forward and reload/stop. `⌘T` new tab,
  `⌘W` close tab (the last one closes the window), `⇧⌘W` close window, `⌘R`
  reload, `⌘⌥R` reload ignoring the cache, `⌘.` stop, `⌘[` / `⌘]` back and
  forward, `⌘1…9` choose a tab, `⌃Tab` / `⌃⇧Tab` cycle. A failed navigation
  replaces the web view with an error page identifying common network and
  certificate problems, with **Reload** and **Go Back** actions. Stopping a
  load does not show an error.
  `⌘`-click and middle-click open links in a background tab. Links such as
  `mailto:` and `tel:` ask before opening another app; local `file:` links are blocked.
- **Page dialogs and uploads.** JavaScript alert, confirm and prompt appear as
  sheets; file inputs open a file chooser. HTTP Basic/Digest login asks for a
  username and password for the current session only. Popup windows without a
  direct link gesture are blocked and shown as a brief notice.
- **Ad blocker.** Blocking is on by default and uses WebKit's content-blocker
  API, not JavaScript injected into the page. Disable it for the current site
  (persisted) or only for the current tab (until the tab navigates) from the
  shield or the tab's context menu. The blocker policy follows a new destination
  without recreating the tab. The first version ships a compact starter
  list of common ad and tracking networks; it blocks their requests but does
  not hide editorial elements, and it is not a full uBlock replacement. The
  full EasyList/EasyPrivacy pipeline is described in the browser analysis.
- **Passwords.** Apple Passwords autofill is not available in the current
  local build. MakiDesk has no built-in password manager. The earlier system
  authorization prototype has been removed because it could not request
  passwords for arbitrary websites. The iCloud Passwords extension requires
  an extension host and a browser identity authorized by Apple; neither is
  available in this build. See the [integration requirements](ARCHITECTURE.md#apple-passwords-integration).
- **Page summary.** The sparkles button, or `⇧⌘S`, extracts the readable text
  of the page and summarizes it with the model selected in Browser settings.
  Apple Intelligence runs on-device. Ollama sends the extracted page text to
  the local server at `127.0.0.1:11434`; choose its installed model in settings,
  with `qwen3.5:4b` as the default. Choose the summary language (page language,
  system language, page language, or one of the main supported languages) and
  maximum length (100–1000 words, default 200) in Browser settings.
  The rendered Markdown displays headings, lists and inline formatting. For
  substantial articles, the model is asked to use the configured limit with an
  overview and key points and supporting details.
  The model is asked to keep shorter pages proportionately brief. Nothing is
  uploaded and the page text is not logged. If Apple Intelligence is unavailable,
  the panel says so. `Copy`, `Regenerate`, `Stop` and `Close` are in the panel.
  The **ChatGPT** button in the left rail prepares the current URL and an
  Italian summary prompt in the official ChatGPT app. It does not send the
  prompt; review it and press
  Send there. Pages that need a login or block ChatGPT's retrieval may not be
  readable.
- **Persistence.** Tabs, pin state, last use, favicon colour, address history
  and blocker exceptions are kept in
  `~/Library/Application Support/MakiDesk/browser-tabs.json`,
  `browser-settings.json` and `browser-history.json`; the web content itself
  is WebKit's. The address history is only used for suggestions, not shown as
  a browsing-history screen.
- **Build and reload.** `task browser:bundle` builds the helper,
  `task browser:run` launches it alone, and `task browser:reload` stops only the
  browser before rebuilding, signing and relaunching it. `task reload` stops
  MakiDesk, Docker, Terminal and MakiDesk Browser before rebuilding and signing
  the whole bundle. `task bundle` embeds the browser in
  `MakiDesk.app/Contents/Applications/MakiDeskBrowser.app`.
- **Extensions.** The extension host is planned for a later phase. The built-in
  blocker is not an extension and works without it.

The browser needs no Accessibility or Screen Recording permission. The
`⌃⌥W` shortcut is global; the `⌘` shortcuts above work only while the browser
window is key.

## BLE scanner

Choose **BLE Scanner** in the MakiDesk menu or utility bar to open the separate
**MakiDesk BLE** app. Press **Scan** to look for nearby Bluetooth Low Energy
devices; the **Stop** button shows the countdown and scanning ends after 25 seconds,
or when you press it. Device
rows show the advertised name (when available), signal strength, and the
system-provided peripheral UUID. macOS CoreBluetooth does not expose BLE MAC
addresses, so the UUID is the available identifier.

The BLE window supports **⌘W** to close, **⌘Q** to quit, and **⌘M** to
minimize. Use **⌃⌘F** for full screen, **⌘⌥=** to grow the window and **⌘⌥-**
to shrink it; the **Window** menu also provides Zoom. Use **⌘R** to start or
stop scanning, and Tab/arrow keys to move between controls and device rows.

Select a device and press **Discover services & characteristics** to connect
and explicitly request its GATT services and characteristic metadata. This
lists UUIDs and supported operations; recognised standard UUIDs show their
Bluetooth SIG names and category icons. The result is cached in memory for the lifetime
of the helper, so selecting that device again restores the result; **Refresh
services & characteristics** performs a new explicit discovery. For a
characteristic marked `Read`, press its **Read** button to request its value;
the app shows hexadecimal bytes and printable UTF-8 text when available. Values
are kept in memory for the helper session. The app never writes characteristic
values, and it does not enable notifications automatically. The BLE connection
stays open after discovery and reads so later requests can reuse it. Select a
different device or press **Disconnect** to close it; the peripheral or macOS
may also end the connection.

When an advertisement includes service UUIDs or manufacturer data, the device
row shows service icons and any recognized Bluetooth SIG company identifier.
The device type is a best-effort category inferred from advertised or cached
services, not a guaranteed product identity. Many devices omit these fields;
in that case the app shows only the fields the device exposed. Standard names
follow the [Bluetooth SIG Assigned Numbers](https://www.bluetooth.com/specifications/assigned-numbers/).
The helper requests Bluetooth access from macOS when scanning first needs it.
Build and launch it on its own with `task ble:run`.

## Clipboard history

`⌃⌥V` opens the last **texts and images** you copied. It is **in memory only** and
disappears when MakiDesk quits.

- In **Settings**, the **Clipboard history** section’s **Collect copied text and images** switch is on
  by default. When it is off, MakiDesk does not read the pasteboard at all: no
  timer runs, and copies made meanwhile are not recorded when you turn it back on.
  The entries already kept stay visible until you clear them.

- Up/Down, Page Up/Down and Home/End move the selection; `↩` or a click pastes
  the selected item into the app you were using. Search filters text and image
  previews, and keyboard navigation follows the visible matches. `Esc` closes.
- **To Shelf** sends the selected item to the shelf (also in the row's context
  menu); an image is decoded from its stored bytes.
- A row shows a small preview of what it holds: a **colour swatch** when the
  text is a colour (`#RRGGBB`, `rgb()`, `hsl()`…), a **thumbnail** for a stored
  image or for a local path/`file://` URL, the text icon otherwise. Remote links
  are not fetched.
- **Images** are kept as their original bytes plus a 96 px thumbnail. The
  budget is **16, 32 or 64 MB** (default 32); when it is exceeded the oldest
  unpinned images go first, and an image that cannot fit is reported instead of
  being kept.
- **Pin** an entry from its context menu: it survives *Clear*, the image budget
  and the 50-item limit. *Clear* removes only the unpinned entries; **Clear
  All…** removes everything after a confirmation. Pins are in memory too, so
  they disappear when MakiDesk quits.
- The history keeps at most 50 distinct entries, newest first, and skips the
  copy's private/concealed types. **Secure input** (password fields) is never
  recorded, and the panel does not open while secure input is active.
- Pasting into another app uses Accessibility and a synthetic `⌘V`. Without the
  permission the item is still put on the clipboard and a HUD tells you.

## QR codes

Choose **QR Code…** in the menu bar or type `qr code` in the Command Box. The
window has **Create** and **Read** modes.

- **Create** accepts text or a URL, then generates a QR image with the selected
  error-correction level. The foreground and background colors can be changed
  with the custom color selector; transparency is disabled. **Rounded modules**
  selects the softer matrix style. Black on white is the default. MakiDesk
  requires at least 4.5:1 luminance contrast before generating a custom color
  combination. This is a contrast heuristic, not a guarantee that every scanner
  will read every color pair. **Copy PNG** puts the image on the
  clipboard; **Save…** writes a PNG where you choose. After changing the text or
  style, the last preview remains visible as a reference, while copying and
  saving stay disabled until you generate the updated code. The **Generate QR
  Code** button stays available in a fixed footer while the form scrolls.
- **Read** scans an image from the clipboard or a file you choose. Vision looks
  for QR codes locally and shows every result it finds. Copy a result, or choose
  **Open Link…** for an HTTP or HTTPS address; links are never opened
  automatically.
- The entered text, decoded content and image are kept in memory until MakiDesk
  quits. Nothing is uploaded or saved unless you explicitly save the generated
  PNG. Reading an image needs no Camera, Screen Recording or Accessibility
  permission.

## Shelf

`⌃⌥D` opens a temporary shelf near the pointer; **shake while dragging** opens
it too (Settings ▸ Panels). It holds files, folders, links, text and images:

- Drop items onto it. File promises from Photos, Safari and Mail are received
  as real temporary files. Each row shows an icon or image thumbnail, a name and
  a detail; × removes it, Delete removes the selection, the header clears all.
- **Quick Look** with `Space` or a double-click (files and links directly; text
  and images through a readable temporary preview).
- **Drag all out** (the handle) or drag a row/selection into Finder or any app.
  A selected row can be dragged alone; `⌘A` selects every item. Dragging a file
  lets the destination move it — Finder moves the original on the same volume
  and the row leaves the shelf; hold Option (or drag to another volume) to copy
  it and keep the row. Text, links and images are always copied. When the last
  item leaves that way the shelf closes by itself, without taking the focus back
  from where you dropped it.
- **Save…** and the context menu copy or move everything to a folder. Text
  becomes a `.txt`, an image a `.png`, a link a `.webloc`; files keep their
  names, with a numeric suffix if needed.
- **New Note** sends the selected text to a new note, leaving the open one as it is.
- A file that moved or disappeared while on the shelf shows **Not available**
  and is skipped when you drag.
- The shelf is temporary: closing it (Esc, ×, `⌃⌥D`) empties it and removes the
  staging folder. With `⌃⌥D` it takes the keyboard; a shake opens it without
  stealing focus, and a second shake moves the open shelf to the pointer.

Settings ▸ Panels has the shake switch, sensitivity (low/medium/high) and
excluded bundle IDs. If you had a shelf opened by a shake and the drag ends
without a drop, it closes itself; a shelf opened with `⌃⌥D` stays until you
close it.

## Dropzones

A dropzone is a command you write, run on what you drop on its tile. The strip
appears under the shelf when the drag reaches it, already filtered to the zones
that accept the current items — incompatible zones are not shown at all (if none
match, the strip says so). Releasing outside a visible tile cancels the drop.
Dropping on a zone runs the command and does not keep the items on the shelf
unless the shelf was empty. Configure the zones in **Settings ▸ Dropzones** (or
**Dropzones…** in the menu).

- **Run without dragging.** Select items in the shelf and press `⌘D` (or the
  bolt button in the footer): the strip appears with the zones that accept the
  selection and the first one highlighted. `←`/`→` choose, `↩` runs, `↑` returns
  to the list, `Esc` closes the strip. The same zones are in the menu bar under
  **Dropzones**, each running on the selection; they are disabled when the shelf
  is closed, nothing is selected, or the file is read-only. Every tile is an
  accessibility element that reads its name and what it will receive.
- **Progress and Stop.** While a command runs, the shelf footer shows its name
  and elapsed seconds with a **Stop** button; stopping ends the whole process
  group, not just the wait. The result appears in a notice, or in the chosen
  destination below.
- **Where the output goes.** *Feedback ▸ Send the output to* chooses the notice
  (stdout excerpt), the clipboard, or the Shelf. Clipboard and Shelf receive the
  files the command produced (or stdout when it wrote none), and the run folder
  is kept because they point at those files.
- **Last run.** The detail view remembers the last run in memory: outcome, exit
  code, duration, the first stderr line and the declared output path. It is
  never written to disk.
- **No `sudo`.** A command whose first step asks for an administrator password
  is refused before a process starts; remove `sudo` to run it.

- **Name and icon.** The icon can be an SF Symbol chosen from a searchable
  preview list, an emoji chosen from a grid, or an image file copied into
  `Application Support/MakiDesk/DropzoneIcons/`.
- **What it accepts.** Files and folders, images (pixel data dragged from apps),
  text, links; optional UTIs such as `public.image` or `com.adobe.pdf`, a
  minimum/maximum item count, and whether a partly matching drop is refused or
  filtered to the matching items.
- **The command.** *Arguments* mode tokenizes the line and runs it without a
  shell: pipes and redirects are plain text. *Shell* mode runs it with
  `/bin/zsh -lc`; placeholders are quoted for you, and quotes around a
  placeholder are refused.
- **Presets.** *Presets…* offers starting points for files (Reveal in Finder,
  Open, ZIP next to the first file, Unzip, Terminal), images (PNG, JPEG, resize
  to 1600 px), the clipboard (copy paths, names or dropped text), and inspection
  (SHA-256, line count, paths, manifest). Applying one replaces the command line,
  the timeout and the output settings, leaves the accepted kinds and limits
  unchanged, and runs nothing. Image conversions allow 300 seconds instead of
  60. The ZIP preset writes `archive.zip` next to the first dropped file and asks
  before replacing it if it already exists.
- **Placeholders.** `{paths}`, `{path}`, `{parent}`, `{text}`, `{textfile}`,
  `{urls}`, `{urlsfile}`, `{manifest}`, `{workdir}`, `{outdir}`, `{name}`,
  `{count}`. `{parent}` is the folder containing the first dropped item, handy
  for writing output next to the source. `{paths}` and `{urls}` expand to one
  argument per item and must be a whole argument; unknown braces stay literal,
  so `awk '{print $1}'` and `jq '{title}'` work. *Preview Resolution* shows the
  final command with sample items.
- **Runtime.** Standard input can be nothing, the dropped text as a file, or
  the JSON manifest. Set a timeout, a working directory and `KEY=VALUE`
  environment variables; `MAKIDESK_*` variables describe the run.
- **Results.** Output goes to `output/` inside the run folder; a notice reports
  the exit code, stderr and a short stdout excerpt, and can reveal the folder.
  Each log file is capped at 256 MiB: a command that writes more is stopped and
  reported as such. When stdout is longer than the 64 KiB excerpt, the clipboard
  and the Shelf receive its log file rather than text cut mid-way.
  The run folder lives under `~/Library/Caches/MakiDesk/DropzoneRuns/` and is
  removed when the command ends unless you keep it, reveal it, or send the
  output to the clipboard or the Shelf (those point at its files). Stopping ends
  the process group MakiDesk started; an app it launched separately, or a
  Shortcut running inside Shortcuts, may keep running.
- **Existing output.** The optional *Check an output path before running* field
  (Runtime) makes the run ask **Run Anyway / Cancel** when that path already
  exists. The ZIP preset fills it with `{parent}/archive.zip`. MakiDesk can only
  guard the path you declare: a custom command that writes somewhere else is
  not intercepted, so for those use a shell `[ -e … ]` guard or a unique name.
- **Confirmation.** The first run, and the first run after the command, mode,
  stdin, environment or working directory changes, asks before executing.
  *Shortcuts…* only fills the line with `shortcuts run <UUID>` and an
  `--input-path` for the zone; it never runs anything by itself.
- *Test with a File…* saves valid changes and runs the command on a chosen file
  (or image) exactly like a drop. *Duplicate* makes a new zone that asks for
  confirmation again.

The zones live in `~/Library/Application Support/MakiDesk/dropzones.json`
(mode 0600). A symlinked or group-writable file is shown but never run; a file
written by a newer MakiDesk is read-only. **Reset to defaults** can delete the
dropzones with their own tick.

## Screenshots

Choose **Screenshots** in the menu-bar menu to open the screenshot library in a
floating window that stays above other windows. It follows the folder macOS
saves screenshots in (Desktop by default) and picks up a change made in System
Settings at the next launch. **Folder…** browses another directory and remembers
it; **Use System Folder** returns to following macOS. Captures are matched by
name and through Spotlight's screen-capture attribute, so renamed files stay
listed; when Spotlight has not indexed the folder, a hint says the list is
name-based and the list keeps working. The list refreshes when its contents
change.

Search by filename, click to select, Command-click to add or remove items, or
drag a selection rectangle from empty space across multiple cards. Clicking
empty space clears the selection. **Select All** and **Clear Selection** apply
to the current search results. Press **Space** or click **Preview** for Quick
Look; Space closes the preview, and Escape dismisses it. Double-click opens an
image in its default app; **Show in Finder** reveals it. Drag a card or a multi-selection to another
app or Finder: the destination can move the original file or copy it. Use
**Move…** to choose a folder, or **Move to Trash** to delete the selection
recoverably. If a destination already has the same name, MakiDesk adds a number
to the moved filename.

The segmented controls sort captures newest-first or oldest-first and group
them as one grid, by month, or by week. The thumbnail-size slider changes the
card size; sort order, grouping and size are remembered. Thumbnails are decoded
off the main thread and kept in a 32 MiB cache, released when the library
closes.

**Recognize Text** in the toolbar reads the selected screenshot without taking a
new capture — no Screen Recording beyond the file already on disk.

**Announce new screenshots** (Settings ▸ Panels ▸ Screenshot, off by default)
puts a notice on screen when macOS saves a capture with `⌘⇧3`, `⌘⇧4` or `⌘⇧5`:
the file name, **Shelf** and **Copy text**. It never takes the focus, stays
silent while a password field has the keyboard, and follows the library's
folder. The notice stays until you use one of its buttons or dismiss it.

**Videos** in the same toolbar also lists screen recordings (`.mov`, `.mp4`):
they get a film badge and their length, Quick Look plays them, and the same
move, trash and drag actions apply. It is off by default. If macOS has not
granted access to the folder (Desktop, Documents, external volumes), the empty
state explains it and offers **Open Privacy Settings**.

## Annotated screenshots

`⌃⌥⇧S`, or **Capture Area…** in the menu, opens the shared area selector — the
same snapping, loupe and `Esc` as text recognition — and then a small editor on
the capture:

| Tool | What it does |
|---|---|
| Arrow | Points at something: drag from the tail to the head. |
| Rectangle | Draws attention to a region without covering it. |
| Pen | Free hand. |
| Highlighter | A wide, translucent stroke that keeps what is under it readable. |
| Hide details | Replaces the region with a mosaic of its own pixels — for names, tokens, faces. |
| Text | Click where the label goes and type it; Return commits it in the current colour. |
| Crop | Drag the part you want to keep and confirm; the marks move with the image and the editor follows its new size. |

- Four colours (red, yellow, blue, black). **⌘Z** undoes the last mark, `Esc`
  throws the capture away, **Return** saves.
- The result is a PNG on the **shelf**, ready to drag into a chat, a note or a
  folder. **Settings ▸ Panels ▸ Screenshot** also copies it to the clipboard.
  The file lives in the shelf's temporary folder and goes away with it.
- Annotations are made on the capture itself, at the selection's own size, and
  the saved image is rendered at the capture's pixel size, so a Retina capture
  stays sharp.
- It needs Screen Recording, like the previews; Accessibility is not involved.
- **⌃⌥⇧W** captures the window in front and **⌃⌥⇧C** the display under the
  pointer, both in the same editor (**Capture Window…** and **Capture Screen…**
  in the menu). Dragging over the selector still snaps to window edges.

### Recording an area

**⌃⌥⇧R**, or **Record Area…** in the menu, opens the same selector; drag the
area to record. The recording starts at once and runs from the menu bar:
**Pause**, **Resume** and **Stop** in the menu, and the menu-bar icon turns into
a red record dot while it runs. The same key stops it.

- The movie is H.264 at 30 fps and lands on the **shelf** when you stop, ready
  to drag into a chat, a note or a folder. The stop notice says how long it ran.
- **Settings ▸ Panels ▸ Screenshot ▸ Record the system's sound too** includes
  what the Mac plays in the movie. The microphone is not used, so no
  microphone permission is involved. A paused stretch is cut out of the movie
  instead of freezing on the last frame.
- A recording that captured nothing (no frames) is discarded instead of leaving
  an empty file; the notice says why.
- Files are written to `~/Library/Application Support/MakiDesk/Recordings` and
  stay there after they leave the shelf.

## Text from the screen

Press `⌃⌥⇧O` and drag over the text you want. MakiDesk recognizes it locally with
Vision, copies the result to the clipboard and shows a short preview. `Esc`, or
a click without dragging, cancels without copying anything.

- The same reading is in the **Text & Color** menu without dragging: **from the
  window under the pointer**, **from the frontmost window** and **from the whole
  screen**. The first two read the window itself, so overlapping windows do not
  get in the way.
- A picture you already have needs no capture and no permission: **Recognize
  Text** is in a shelf row's context menu for an image (or an image file) and in
  the screenshot library's toolbar for the selected screenshot.
- **An image on the clipboard** needs no capture either: **Recognize Text from
  the Copied Image** in the same menu reads it directly, downscales it if it is
  larger than 4000 px on one side, and sends it to Vision. A copy that the app
  marked private (`org.nspasteboard.ConcealedType`) is refused instead of read.
- OCR orders text by visual rows from top to bottom, then from left to right
  within each row. Blocks on the same row are joined with spaces; a large gap
  between rows becomes a blank line. Same-height columns are read across each
  row, rather than as separate column-sized passages.
- The notice that reports the result also offers **New Note** and **Send to
  Shelf**. When secure input is active, it offers **Save to History** for an
  explicit history insertion; with **history only**, it also offers **Copy**,
  which marks the pasteboard text concealed. When secure input is off, **Copy**
  remains available for history-only results.
- A **Reading text…** notice stays on screen while Vision works — a large area
  can take a couple of seconds — and goes away on its own when the result or the
  error arrives. It is excluded from screenshots and recordings, like every
  notice.
- Small images are enlarged for recognition when their long side is under
  800 px (up to 3×); larger images stay at their captured size up to 4096 px
  on the long side. Oversized images are reduced to that 4096 px limit. OCR
  ignores blocks below 0.3 confidence when multiple blocks were found, while
  keeping a sole block even when its confidence is low.
- Vision's text detector can fail to start (the framework reports an E5RT
  compile error, typically after a long uptime or a wake): MakiDesk retries once
  and then says so instead of showing a raw error code. Restarting the app
  usually clears it; if it persists, restart the Mac. The failure is logged as
  `ocr failed attempt=… domain=… code=…` without any of the text read.
- **Settings ▸ Panels ▸ Text recognition** chooses where the text goes:
  **clipboard**, **clipboard and history** (the default) or **history only**,
  which leaves the system pasteboard untouched. While secure input is active,
  clipboard-and-history copies are marked concealed and skipped by history;
  history-only performs no automatic write. Use **Save to History** in the
  result notice to add the recognized text explicitly. The notice's title says
  when the history insertion was skipped.
  It also chooses whether the clipboard panel opens after recognizing: never
  (default), only when the text is not copied, or always. The panel never opens
  for a stale result or after you have switched to another app. The clipboard
  history lives in memory only, so “history only” keeps no copy after MakiDesk
  quits; the same section chooses fast or accurate recognition and language
  correction, and the language is detected automatically.
- Screen Recording is required by the sources that take a picture (area, window,
  screen). Reading a shelf image or a screenshot file needs no permission at
  all. The image is not written to disk and nothing is uploaded. The first use loads Vision's models (about
  100 MB), which stay in memory while MakiDesk runs.
- If no text is found, the clipboard is left untouched.

## Colour picker

Press `⌃⌥⇧E`, move the loupe over the point you want and click. The loupe shows
a square with the colour under the pointer and its hex value; the click copies
that colour in the chosen format and the notice shows hex, RGB and alpha.
Point mode is a click, not a selection: dragging only moves the loupe, and a
rectangle is never drawn.

- **Settings ▸ Panels ▸ Tools ▸ Color picker** chooses the format copied: `#RRGGBB`,
  `#RRGGBBAA`, `rgb(r, g, b)`, `rgba(r, g, b, a)`, `hsl(h, s%, l%)`,
  `hsla(h, s%, l%, a)`, or an `NSColor` snippet for Swift.
- The same settings section shows the last 12 recent colours for this session.
  Select one, edit it with the colour selector and choose **Copy** to copy the
  edited value in the selected format. **Clear samples** clears only this
  session palette. Samples are not saved to disk.
- Values are converted to sRGB, so they match other colour tools; a display
  that is not colour-calibrated can still show a different colour from another
  one.
- Screen Recording is required, like OCR. The capture is read in memory and
  never written to disk. `Esc` cancels. With the clipboard history on, the
  colour is kept there like any other copy, and the row shows its swatch.

## Measure

Press `⌃⌥⇧M` and drag over anything on screen. While you drag, the overlay shows
width × height, ΔX/ΔY, the diagonal, its angle and the area; releasing pins the
measurement in place with a small badge that copies the values or dismisses it.

- `⇧` keeps a square, `⌥` measures out from the centre (both can combine).
- Values snap within 6 pt to window and display edges **and centres**; the
  badge says which axis snapped. A dashed accent guide with a magnet dot shows
  the candidate as the pointer approaches it, before the drag, and stays on the
  snapped side while dragging. The other sides of the window that produced the
  snap are outlined faintly, so the whole window is readable.
- The snap is sticky: once a side catches an edge it stays there until the
  pointer pulls it about 10 pt away, which avoids flicker on the tolerance
  boundary. Only the sides you are dragging snap; the starting corner stays
  where you pressed.
- Pressing locks the guide that is visible: if the pointer is on a dashed line,
  the measurement starts exactly on that edge or centre, so the first movement
  cannot miss it.
- A measurement stays until its ✕ or **Measure ▸ Clear Measurements**; up to
  eight at once. Nothing is written to disk.
- **Settings ▸ Panels ▸ Measure** or **Measure ▸ Units** chooses points (exact),
  device pixels, or millimetres and inches estimated from the display's reported
  physical size.
- Geometry needs no permission. The loupe appears only when Screen Recording is
  granted; without it, measuring works the same.
- `Esc` cancels while dragging. The badge's **Copy** button puts the values on
  the clipboard (the clipboard history keeps them when it is on).

## Disk and CPU

The free space on the start-up disk sits beside the menu-bar icon, and the
**System** menu reports the same figures next to the CPU watch.

- The figure is what Finder calls available: the free blocks plus the space
  macOS can purge. The **System** menu repeats it with the total and the share,
  and adds the strict count when the purgeable allowance is worth naming. Units
  are decimal, so the number matches Finder and Storage settings.
- **Settings ▸ System ▸ Menu bar** chooses *Always*, *Only below the warning
  level* or *Never*, a size or percentage format, and the warning level (10 GB
  by default; 0 turns the warning off). Below it the label turns orange and one
  notice a day offers Storage settings.
- The space is read once a minute on a worker, and the label keeps its last
  value while a menu is open, so the menu cannot close under the pointer. A
  mount, an unmount, waking from sleep or **System ▸ Refresh Disk Now** reads it
  immediately.
- **CPU alerts** watch the processes MakiDesk can inspect, every 15 seconds, and
  report one that stays above the threshold (100% of a core by default) for the
  whole window (10 minutes). Three samples in a row arm the rule and two quiet
  samples reset it, so a single dip does not restart the window. The notice
  names the process and its share, shows what else is busy, and offers
  **Activity Monitor** and **Snooze 1 hour**.
- One process is named at a time, at most once every 30 minutes per episode; a
  different hot process waits five minutes. A process that restarts, even with
  the same PID, starts a new episode.
- Root-owned daemons cannot be read from a user app. When the machine total is
  high and the readable processes do not explain it, the notice says **System
  processes** rather than naming the wrong one.
- **Settings ▸ System ▸ CPU alerts** sets the threshold (50–800% of a core), the
  window (1–60 minutes) and whether a second copy also goes to Notification
  Center. That copy is opt-in: macOS asks for permission when you switch it on,
  and the in-app notice works without it. The **System** menu shows the current
  total and the three busiest processes, and turns the watch back on if it is
  off.
- Nothing is polled while CPU alerts are off. Waking from sleep forgets the
  baselines, so a slept-through gap is never reported as sustained load, and no
  process name or path is written to a log.

## Ports

**System ▸ Ports…** (or the `ports` command) lists the TCP sockets in `LISTEN`,
with the port, the process and its pid, and the addresses. It reads `lsof` when
the window opens and on **Refresh**; nothing polls while it is closed.

- Type in the field to filter by port, process, pid or address.
- **Terminate** asks first, naming the process, pid and port; it then sends
  `SIGTERM` (never `SIGKILL`, never `sudo`). A process of another user is
  reported as a permission error. A process that ignores `SIGTERM` stays in the
  list after the refresh.
- lsof normally sees the ports of the current user; system daemons it cannot
  inspect are simply absent.

Use **Settings ▸ Panels ▸ Pointer ▸ Show pointer effect** to start or stop the presentation directly.

## Keyboard sound feedback

Open **Settings ▸ Keyboard Sounds** and turn on **Play sounds as I type**.
MakiDesk then asks for **Input Monitoring**. Choose the Soft, Crisp, Low or
Quack synthesized sound or switch to an imported sound pack, choose the trigger
phase and adjust its volume. The **System** menu has a
Keyboard Sounds switch for quick mute and a **Configure Keyboard Sounds…**
shortcut to this section; **Try** previews the selected sound.

Choose whether the sound plays on key press, key release or both. A held key
plays only once; in both mode synthesized feedback uses distinct press and
release timbres. In **Sound packs**, drag a Mechvibes ZIP onto the import area
or choose it with **Choose ZIP…**. Imports are kept in the library. Set **Sound source** to **Sound pack**,
then use **Sound** to switch between them. Mechvibes V2 packs with one WAV, MP3, FLAC or OGG
file are supported. OGG import converts locally to WAV using FFmpeg from Homebrew.
The library lists imported packs with **Press** and **Release** preview buttons
and a delete button. Deleting the active pack selects another imported pack, or
returns to synthesized sounds when the library is empty. The pack and its license
stay in Application Support. Sounds from different keys
can overlap. Find packs at
[mechvibes.com/sound-packs](https://mechvibes.com/sound-packs).

The listener is passive and runs only while the setting is on. It reads virtual
key codes and press/release phases in memory to select a local sound clip; it
does not read characters, typed text or the app in front. Sound is generated
locally or read from the pack you import; no pack is downloaded automatically.
If permission is not granted yet, enable MakiDesk in **System Settings ▸ Privacy
& Security ▸ Input Monitoring**, then return to MakiDesk.

## Notifications

MakiDesk reports results with a small notice. Each one carries a state that
tints its icon and border: grey for information, the theme accent for a
confirmation, green for success, orange for a warning and red for an error.
Notices appear on the display and in the corner chosen in
**Settings ▸ Notifications**, and are excluded from screenshots and recordings.

- Up to two notices are visible at once; the rest wait in a queue, so two
  results in a row are both readable. Errors stay twice as long as
  confirmations (with a three-second floor); progress notices such as
  *Receiving files…* or *Transferring shelf items…* update in place and
  disappear when the work ends.
- **Sticky notices.** With *Keep errors until I dismiss them* on, an error has
  no timer and waits until you take it away: **click anywhere on the notice**
  (the ✕ in its corner only says so). **Dismiss All Notices** in the menu closes
  everything at once. Sticky notices sit in their own lane, so they never hold
  back the notices that close by themselves, and the newest three are kept. Off
  (the default), nothing changes: every notice closes after its duration.
- A notice can carry **actions**: the timer's *Time's up* offers **5 more
  minutes**, and using an action closes the notice.
- **Settings ▸ Notifications** sets placement (bottom or top, centre or right),
  the display (active display or pointer), the base duration, the text size
  (the icon, padding and corners grow with it), compact mode, the VoiceOver
  announcement, sticky errors and whether to keep a history. One **Preview**
  button per state shows it with the current placement, size and theme; the
  error one follows the sticky option. With *Reduce Motion* on, notices appear
  without the short fade.
- **Notification History…** in the menu (or from Settings) lists the last 50
  notices. Search, press Return to copy the selected message, or Clear to empty
  the list. History lives **in memory only** and disappears when MakiDesk quits:
  messages can name windows, zones and paths.

## Settings

Open Settings with **⌘,** or from the menu. The Settings window has a **sidebar**
on the left; its search finds common settings and navigates to the relevant
section. The section you pick is
remembered for the next time, and opening **Dropzones…** from the menu goes
straight to that section. Pages that hold several groups of options — General,
Windows, Panels and Notifications — begin with a native **segmented control**
for sub-sections (Permissions · Behaviour · About, Placement · Focus · Overlay
· macOS, and so on), pinned above the scrolling content so it remains available
while you adjust options. The sub-section is a place inside the page, not a preference:
reopening Settings starts at the first one.

- **General** — permissions and **Copy diagnostics** (a short report on the
  clipboard for a bug report), build, animations, keyboard shortcuts,
  licensing, reset and finish setup.
- **Windows** — gap, drag-to-snap key, macOS tiling, focus border, overlay.
- **Layouts** — suggested layout behaviour and the seven content weights.
- **Panels** — shelf shake settings, the checklist card (visibility, opacity,
  width, corner and display), the countdown card (visibility, opacity, corner
  and display), the window switcher/search appearance (including the groups
  column, whether to show empty groups and announcements), the utility bar (pointer reveal, taller three-row
  layout, labels and the buttons file), the annotated screenshot's clipboard copy, the notice for screenshots
  macOS saves, and text recognition quality and correction. The display choice
  *Active display* is the monitor of the last window focus or pointer move;
  *Mouse pointer* pins a card to wherever the pointer is at that moment.
- **Keyboard Sounds** — opt-in key feedback, synthesized preset, volume and
  Input Monitoring permission.
- **Terminal** — font family and size, shell command, quake height and SSH
  profiles; the terminal follows the theme chosen in Panels ▸ Look and applies
  changes without a restart.
- **Groups** — rename, empty and inspect the nine groups.
- **System** — the free space beside the icon (when to show it, its format, the
  warning level) and the CPU watch (on or off, the threshold and window, the
  optional system-notification copy).
- **Dropzones** — the commands run by dropping on the shelf strip: accepted
  kinds, command and placeholders, runtime, feedback, and *Test*.

The window is a normal macOS window — its own title bar, with close, minimise and
zoom — that stays below System Settings when granting permissions. It opens at
800 × 580 or larger, so nothing is clipped beside the
sidebar. The window is painted with the selected
palette theme — background, cards, accent and a matching light or dark
appearance for the native controls — and takes keyboard focus when it opens.
The theme accent also paints the text caret and the selection in every field of
the app, Notes included, instead of leaving them system blue.
**System** may use native materials where they add depth: the utility bar and
the floating command box and timer field follow the desktop, while the
checklist and the countdown card stay solid so their text remains readable.
Every custom palette is painted with its exact colours; when a palette's card
and window colours are very close and the text keeps enough contrast, the cards
take a slightly lifted tone derived from the same palette. The selected control
or tab receives a small shift toward the theme accent, so it stays distinct
from the raised cards even in palettes where the two used to match.
**Reduce Transparency** turns any material into a solid surface.
The Look theme picker also includes GitHub Light and Dark, Everforest Dark and
Monokai. The existing Plum, Arctic, Midnight, Caramel and Graphite palettes
are based on Dracula, Nord, Tokyo Night, Gruvbox and One Dark respectively;
the Terminal follows each selected palette with matching ANSI colours.
**Reset to defaults** asks whether groups, notes, clipboard history and
dropzones should go too; settings always reset. Reset requires clicking its
button; Return does not confirm it, and Esc cancels.

## Keyboard shortcuts

The default shortcuts now use `⌃⌥` for the first level and `⌃⌥⇧` for the second; clipboard history is `⌃⌥V`. Existing custom shortcuts are preserved when the settings file is upgraded.

The full list is in the **Keyboard Shortcuts…** window (menu or Settings ▸
General), searchable by name or key, with the current theme. Three prefixes say
where a key acts: **`⌥`** the panels (`⌥⇥`, `⌥Space`), **`⌃⌥`** the first level
(`⌃⌥V`, `⌃⌥←`, `⌃⌥G`), and **`⌃⌥⇧`** the second level
(`⌃⌥⇧S`, `⌃⌥⇧V`, `⌃⌥⇧A`). The same letter may appear at both levels. The
main global keys:

| Area | Shortcuts |
|---|---|
| Window | `⌃⌥← → ↑ ↓`, `⌃⌥U I J K`, `⌃⌥↩`, `⌃⌥C`, `⌃⌥P`, `⌃⌥F`, `⌃⌥M` |
| Layouts | `⌃⌥G`, `⌃⌥S`, `⌃⌥A`, `⌃⌥⇧G` |
| Panels | `⌥⇥`, `⌥⇧⇥`, `⌥Space`, `⌃⌥V`, `⌃⌥D`, `⌃⌥L` |
| Timers | `⌃⌥T` |
| Screenshots | `⌃⌥⇧S`, `⌃⌥⇧W`, `⌃⌥⇧C`, `⌃⌥⇧R` |
| Text from the screen | `⌃⌥⇧O` |
| Colour picker | `⌃⌥⇧E` |
| Measure | `⌃⌥⇧M` |
| Command box | `⌃⌥R` |
| Groups | `⌃⌥1…9`, `⌃⌥⇧1…9` |
| Focus | `⌃⌥⇧V`, `⌃⌥⇧A`, `⌃⌥⇧Z` |
| Focus dim, focus border | `⌃⌥⇧D`, `⌃⌥⇧B` |
| Pointer effects | `⌃⌥⇧P`, `⌃⌥⇧X` |
| Peek | `⌃⌥⇧H`, hold `⌃⌥H`, clear `⌃⌥⇧K` |

The mini-map has no global key: it is in the menu and in Settings ▸ Panels.

Pressing `⌥⇥` / `⌥Space` shows the switcher even if MakiDesk is not the active
app. The palette's own keys are listed in the same window (arrows, `↑`/`↓` into
the Applications shelf, `↩`, Space, `Esc`, `⌘1…9`, `⌥1…9`, `⌥Q`, `⌥⇧Q`, `⌥M`,
`⌫`).

### Every key

The table below is generated from the app's own table, with
`task docs:shortcuts`; a test fails when it falls behind.

<!-- shortcuts:begin -->

**Window**

| Command | Keys | Where |
|---|---|---|
| Left column | `⌃⌥←` | Window |
| Right column | `⌃⌥→` | Window |
| Top row | `⌃⌥↑` | Window |
| Bottom row | `⌃⌥↓` | Window |
| Full height — both vertical arrows | ⌃⌥↑ + ↓ | Gesture |
| Full width — both horizontal arrows | ⌃⌥← + → | Gesture |
| Top-left quarter | `⌃⌥U` | Window |
| Top-right quarter | `⌃⌥I` | Window |
| Bottom-left quarter | `⌃⌥J` | Window |
| Bottom-right quarter | `⌃⌥K` | Window |
| Center / full / golden — cycle | `⌃⌥↩` | Window |
| Center | `⌃⌥C` | Window |
| Golden ratio (φ) | `⌃⌥P` | Window |
| Toggle full screen | `⌃⌥F` | Window |
| Minimize | `⌃⌥M` | Window |
| Snap while dragging | ⌥ + drag | Gesture |

**Layouts**

| Command | Keys | Where |
|---|---|---|
| Grid — every window in view | `⌃⌥G` | Window |
| Golden spiral — every window in view | `⌃⌥S` | Window |
| Suggested layout | `⌃⌥A` | Window |
| Content-weighted — areas follow the content | `⌃⌥⇧G` | Second level |

**Panels**

| Command | Keys | Where |
|---|---|---|
| Window switcher | `⌥⇥` | Panel |
| Window switcher — backwards | `⌥⇧⇥` | Panel |
| Search windows and applications | `⌥Space` | Panel |
| Clipboard history | `⌃⌥V` | Window |
| Shelf | `⌃⌥D` | Window |
| Checklist | `⌃⌥L` | Window |

**Focus**

| Command | Keys | Where |
|---|---|---|
| Send the front window away | `⌃⌥⇧V` | Second level |
| Everything back | `⌃⌥⇧A` | Second level |
| Undo one step | `⌃⌥⇧Z` | Second level |

**Groups**

| Command | Keys | Where |
|---|---|---|
| Recall group 1 | `⌃⌥1` | Window |
| Add / remove the front window from group 1 | `⌃⌥⇧1` | Second level |
| Recall group 2 | `⌃⌥2` | Window |
| Add / remove the front window from group 2 | `⌃⌥⇧2` | Second level |
| Recall group 3 | `⌃⌥3` | Window |
| Add / remove the front window from group 3 | `⌃⌥⇧3` | Second level |
| Recall group 4 | `⌃⌥4` | Window |
| Add / remove the front window from group 4 | `⌃⌥⇧4` | Second level |
| Recall group 5 | `⌃⌥5` | Window |
| Add / remove the front window from group 5 | `⌃⌥⇧5` | Second level |
| Recall group 6 | `⌃⌥6` | Window |
| Add / remove the front window from group 6 | `⌃⌥⇧6` | Second level |
| Recall group 7 | `⌃⌥7` | Window |
| Add / remove the front window from group 7 | `⌃⌥⇧7` | Second level |
| Recall group 8 | `⌃⌥8` | Window |
| Add / remove the front window from group 8 | `⌃⌥⇧8` | Second level |
| Recall group 9 | `⌃⌥9` | Window |
| Add / remove the front window from group 9 | `⌃⌥⇧9` | Second level |

**Timers**

| Command | Keys | Where |
|---|---|---|
| New timer… | `⌃⌥T` | Window |

**Peek**

| Command | Keys | Where |
|---|---|---|
| Designate / undesignate the front window | `⌃⌥⇧H` | Second level |
| Peek at it while held | hold ⌃⌥H | Gesture |

**Text & colour**

| Command | Keys | Where |
|---|---|---|
| Recognize text from a selected area | `⌃⌥⇧O` | Second level |
| Pick a colour from the screen | `⌃⌥⇧E` | Second level |

**Screenshots**

| Command | Keys | Where |
|---|---|---|
| Annotate a screenshot | `⌃⌥⇧S` | Second level |
| Annotate a window | `⌃⌥⇧W` | Second level |
| Annotate the whole display | `⌃⌥⇧C` | Second level |
| Record an area | `⌃⌥⇧R` | Second level |

**Measure**

| Command | Keys | Where |
|---|---|---|
| Measure an area | `⌃⌥⇧M` | Second level |
| Keep a square | ⇧ + drag | Gesture |
| Measure from the centre | ⌥ + drag | Gesture |
| Snap to windows and displays | auto | Gesture |

**Pointer**

| Command | Keys | Where |
|---|---|---|
| Locate pointer | `⌃⌥⇧P` | Second level |
| Pointer effects on / off | `⌃⌥⇧X` | Second level |

**App**

| Command | Keys | Where |
|---|---|---|
| Settings… | `⌃⌥,` | Window |
| Keyboard Shortcuts… | `⌃⌥/` | Window |
| Screenshots | `⌃⌥Y` | Window |
| Run a command… | `⌃⌥R` | Window |
| Show / hide the focus border | `⌃⌥⇧B` | Second level |
| Dim everything but the focused window | `⌃⌥⇧D` | Second level |
| Focus the selected windows | `⌃⌥⇧F` | Second level |
| Leave the group in use | `⌃⌥⇧0` | Second level |
| Clear the peek designation | `⌃⌥⇧K` | Second level |
| Apply the suggested layout | `⌃⌥⇧↩` | Second level |
| Utility bar | `⌃⌥B` | Window |
| Terminal | `⌃⌥O` | Window |
| Terminal quake | `⌃⌥Q` | Window |
| Docker | `⌃⌥E` | Window |
| Browser | `⌃⌥W` | Window |
| Notes | `⌃⌥N` | Window |

<!-- shortcuts:end -->

### Changing a shortcut

Click the key next to a global command (or its `⋯` menu ▸ **Record new
shortcut…**) and press the combination you want. **Esc** cancels, `⌫` turns the
command off without closing the window. A combination needs `⌃` or `⌥`: `⌘`
alone would take a standard shortcut from the front app, and `⇧` alone would
take ordinary typing.

MakiDesk refuses a combination that another command already uses and names the
row that owns it, and it refuses `⌃⌥H`, which is held for the peek. A row
another app owns is marked *In use by another app*: record a different
combination for it. On any refusal the previous shortcut stays in force.

The `⋯` menu also has **Turn off** and **Restore default**; the arrow on a
changed row restores that one, and **Restore all** at the top puts every
shortcut back. Changes take effect immediately and are stored in
`shortcuts.json` in the Application Support folder; a file that cannot be read
is set aside as `shortcuts.json.bak` and the defaults are used, so a bad file
never leaves the app without shortcuts. If an update of the default table cannot
be written back, the HUD says the file was not saved and the next launch tries
again.

## Troubleshooting

**Accessibility is required after a rebuild.** macOS ties the permission to the
app's code identity. Build and sign with `task open` (stable local identity) and
re-add MakiDesk if the entry is stale. `task reset-permission` clears the old
entry. See [Development](DEVELOPMENT.md).

**No live previews.** Grant **Screen Recording** in System Settings. Without it
the switcher shows app icons and the content-weighted layout uses the priors
only; everything else works.

**A shortcut does nothing.** Another app may own it; Settings ▸ General shows
the count. Quit the other app or change its shortcut.

**A window refuses to resize.** Some apps (panels, dialogs, some Electron apps)
do not accept a frame. A size that differs only by the app's own rounding (a
character cell, a title bar) is accepted silently; a real refusal is reported
once, in the status line/HUD, instead of writing the same frame again. The floor
that window showed is remembered for the rest of the session.

**A window is on another Space.** macOS does not provide a public API to move a
window between Spaces. MakiDesk only moves windows on the current desktop.

**Where is my data?** Notes in `~/Library/Application Support/MakiDesk/Note/`;
groups in `groups.json`, remapped shortcuts in `shortcuts.json` and the timers
in `timers.json` in the same Support folder; clipboard and shelf are
memory/temporary. The reset sheet can remove notes and groups; a timer goes
when you delete it.

**Uninstall.** Quit MakiDesk, drag it to the Trash, then remove
`~/Library/Application Support/MakiDesk/` if you do not want the data. Revoke
the permissions in System Settings.
