# MakiDesk Terminal — F0 spike and F1 work in progress

The terminal helper is a separate app that owns shells, workspaces and split
panes while MakiDesk launches it and configures it. This file records what the
code actually does.

The package is deliberately apart from the root package: `swift build` at the
repository root must keep working without the GhosttyKit binary.

## Try it

```sh
task terminal:fetch     # once: downloads and verifies the pinned GhosttyKit
task terminal:bundle    # builds and assembles dist/MakiDeskTerminal.app
open dist/MakiDeskTerminal.app
```

`task terminal:run` does both and opens the app. From a bundled MakiDesk, `⌃⌥O`
or the menu bar's **Terminal** item launches the same helper from
`Contents/Applications/`. A development `swift run` looks for
`dist/MakiDeskTerminal.app`.

To run without the user's zsh startup files (useful when they ask for
`~/Downloads` or network access):

```sh
MAKIDESK_SPIKE_CLEAN_SHELL=1 dist/MakiDeskTerminal.app/Contents/MacOS/MakiDeskTerminal
```

The bundle is ad-hoc signed by the script; `task sign` signs it with the project
identity before the outer app.

## What is there

- **GhosttyKit engine:** a login shell in a PTY, Metal rendering, keyboard and
  `NSTextInputClient`, mouse, clipboard, Option-as-Meta, resize/reflow, title and
  cwd actions.
- **Workspaces in a sidebar:** add/close, selection and drag to reorder
  (`⌃⌘↑`/`⌃⌘↓` from the menu); the current row has an accent bar, and rows
  with more than one pane show the count. Each workspace owns a binary split
  tree.
- **Splits:** side-by-side and stacked, draggable dividers, focus border, close
  pane, close workspace; surfaces are reused across rebuilds, so switching
  workspaces never restarts a shell.
- **Closing safely:** `⌘W` closes the focused pane, the workspace when it has
  one pane, and hides the window when that is also the last workspace. A pane
  whose foreground process is deeper than its shell, or that runs an SSH/tmux
  configured command, asks for confirmation first (`TerminalProcessTree`, with
  `ghostty_surface_needs_confirm_quit` as the fallback; the parent walk uses
  `sysctl` because `proc_pidinfo` refuses the setuid `login`); cancelling
  restores the pane's keyboard focus. The quake is only hidden.
- **Persistence:** `Terminal/workspaces.json` holds titles, split tree, ratios,
  selection, each pane's last directory and its command (SSH included); it is
  atomic and versioned, and a corrupt file is quarantined. Newer-format layout
  and window-state files are kept read-only; the helper warns when it cannot
  persist changes. Debounced layout and frame writes run off the UI thread, and
  quitting flushes the latest state before closing. Scrollback is not saved.
  `Terminal/window.json` holds the main window's frame and both sidebar widths;
  they are restored when the window returns, and the frame is used only when a
  title-bar-sized part still meets a display, otherwise the window is centered.
- **SSH profiles:** settings.json entries become `ssh` command lines in a new
  workspace from the sidebar's + menu; keys and prompts stay with ssh.
- **tmux:** when installed, each pane uses a stable `tmux new-session -A`
  session, including default shells, SSH and Docker commands. Quitting or
  crashing the helper detaches; reopening reattaches. Explicitly closing a pane
  or workspace detaches its tmux clients, leaving the sessions alive. The
  **+** menu has a separate action to end the focused managed session. New
  MakiDesk sessions use the `makidesk-terminal` socket and `/dev/null` tmux
  configuration; pre-existing saved and explicitly attached sessions stay on
  the default socket. External attachments save the session ID, creation time
  and server generation; a mismatch asks the user to select the session again.
  Restored managed commands attach only and do not replay
  their startup command if the session is gone. Saved layouts migrate to
  per-pane sessions on launch; orphaned sessions are discovered on both
  sockets if a crash preceded the layout write. Managed sessions retain up to
  10,000 lines of tmux history. The **New tmux Session** preset is
  still available. Without tmux, panes use ordinary shells and do not survive
  helper termination. Common tmux paths are checked before PATH. Panes also get
  `MAKIDESK_TERMINAL=1` and `MAKIDESK_WORKSPACE_ID` in their environment.
- **Clear (`⌘K`):** runs Ghostty's `clear_screen`. For a tmux-backed pane,
  Ghostty only sees the alternate screen, so a worker also sends `C-l` to the
  active tmux pane and then drops its history; full-screen programs and copy
  mode are left untouched.
- **tmux and Git controls:** workspace rows distinguish tmux panes from
  ordinary shells. The + menu can list and attach tmux sessions that have no
  attached clients by their session name; an empty list is
  distinct from a tmux command failure. Enumeration and status changes have
  bounded timeouts and output, and a newer status preference supersedes stale
  retries. Terminal settings set tmux's global status option on the dedicated
  MakiDesk socket and pass the preference into new managed sessions; explicitly
  attached sessions on the default server keep their existing options. The
  **MakiDesk tmux Sessions** menu lists
  managed sessions with attached-client counts and actions to reconnect, detach
  this helper's client, or end the session. The right sidebar shows
  changed and untracked files for the focused pane's Git repository as an
  expandable path tree and collapses outside a repository. For tmux panes it
  reads the live pane directory; Git status is read locally on a worker and is
  not persisted. The sidebar distinguishes a missing repository from Git
  failures and pauses periodic refresh while its window is hidden. Its divider
  is draggable and follows the selected helper theme; both sidebar widths are
  restored from `window.json`. Changed-file rows are green for added or
  untracked files, yellow for modified or renamed files, and red for deletions.
  The helper restores whether this sidebar was open or closed on the last run.
- **Workspace names:** use **Workspace ▸ Rename Workspace…** to set a saved
  custom title that shell title updates do not replace.
- **Settings and theme:** `Terminal/settings.json` (font, cursor shape and
  blink, scrollback size, selection copy, pointer hiding, shell command,
  quake height) and `Terminal/theme.json`
  (MakiDesk palette plus the theme's sixteen ANSI colours, plus the
  surface/text/accent colours for the helper's own sidebar and title bar) are
  written by MakiDesk; the helper reloads them on `settingsChanged` and
  `themeChanged`. The generated config disables Ghostty's shell-integration
  cursor so the chosen shape shows at the prompt.
- **Container terminal:** a typed `dockerExec` message from MakiDesk opens a
  workspace running `docker exec -it <container> <shell>`; the container
  reference and the shell are validated, and the command is saved with the
  layout like an SSH session. The Docker helper never connects to the terminal
  socket directly; MakiDesk relays the request.
- **Agent status CLI:** `Contents/Resources/bin/makidesk status working`,
  `waiting` or `done` connects to the helper socket, reads
  `MAKIDESK_WORKSPACE_ID` and only updates a sidebar dot. The helper recreates a
  stable link at `~/Library/Application Support/MakiDesk/Terminal/bin/makidesk`
  and exports its path as `MAKIDESK_CLI` in each pane; quote it in the shell.
  A helper started before an update does not have the new variables: quit and
  reopen it.
- **Codex account usage:** one sidebar card reads account-wide quota windows,
  reset times, and optional token activity from Codex app-server. It uses the
  local Codex CLI with the documented stdio JSON-RPC handshake and read-only
  account methods; it does not read auth files or conversation logs. Refresh is
  manual or about every five minutes while the main window is visible. Data
  stays in memory, and failed refreshes mark the previous snapshot stale. The
  card is separate from each workspace's agent status.
- **Automatic agent hooks:** `makidesk hooks install` (or the opt-in switches in
  Settings ▸ Terminal ▸ Agents) merges its lifecycle handlers into
  `~/.claude/settings.json` or `~/.codex/hooks.json`. Claude Code reports
  `UserPromptSubmit` as working, a permission or input notification as waiting,
  and `Stop`, `StopFailure` and `SessionEnd` as done. Codex has no notification
  event, so `PermissionRequest` is waiting, `PreModelRequest` returns to working
  after the approval and `Interrupt` joins `Stop` and `SessionEnd` as done. `AgentHooks` in `MakiShared` owns the merge, the marker
  that identifies MakiDesk's handlers, and the one-time `.makidesk-backup`;
  `uninstall` removes only those handlers. The handlers call `makidesk hook`,
  which exits 0 and prints nothing when the session is not inside a MakiDesk
  pane. Codex asks the user to trust new hooks with `/hooks` first.
- **Notifications and attention:** OSC 9/777 desktop notifications are
  forwarded over the socket (`attention`) and shown as MakiDesk notices; the
  workspace gets a dot in the sidebar, cleared by selecting it or returning to
  the window. A failed or long command (OSC 133) marks it too. A terminal bell
  beeps and marks its workspace when that workspace is not in front. Nothing
  is written to disk.
- **Two-app boundary:** `MakiShared` (framing and messages) and a Unix socket
  (`0600`) with a handshake, peer pid check, retries and notices. The envelope
  `version` is authoritative: missing versions are treated as legacy v1,
  unsupported versions are rejected, and the optional handshake
  `protocolVersion` must match when present. The helper is
  `.regular` while its main window is open; closing it hides the window and
  switches to `.accessory`, leaving every surface and process alive. Quit is the
  only action that ends them and it confirms first. Signing is inside-out.
- **Menus:** a MakiDesk menu with Open MakiDesk and Terminal Settings… (`⌘,`);
  New Workspace `⌘T`, New Split Right `⌘D`, New Split Down `⇧⌘D`,
  Workspace 1…9 `⌘1`…`⌘9`, Previous/Next Workspace `⌃⌘←`/`⌃⌘→`,
  Move Workspace Up `⌃⌘↑`, Move Workspace Down `⌃⌘↓`,
  Focus Pane `⌘⌥←/→/↑/↓`, Zoom Pane `⇧⌘↩`, Equalize Splits `⌃⌘E`,
  Close Pane or Workspace `⌘W`, Close Workspace `⇧⌘W`,
  Find `⌘F` (next `⌘G`, previous `⇧⌘G`),
  Show Quake in View.
- **Find bar:** one per window, over the focused pane; the needle is sent to
  Ghostty as a `search:` binding action and the match total and selection come
  back as surface actions. `Esc` ends the session and returns the keyboard to
  the shell; each pane keeps its last needle for the run.
- **Image paste:** an image with no text on the clipboard is encoded to PNG on a
  worker under `Terminal/pasted-images/` and its shell-quoted path is typed at
  the cursor; the files are pruned to the newest 100 and a week at launch and
  after each paste.
- **Accessibility:** the pane is an `AX` text area whose value is the active
  screen, with selected text and range; dictation and accessibility writes are
  inserted at the cursor (multi-line as one paste, trailing newline as Return).
  `TerminalAccessibilityText` in `MakiTerminalCore` caches the snapshot and
  diffs a written value against what the client read.
- **Rendering follows the screen:** panes of unselected workspaces, a hidden
  quake, a minimized window and a hidden app are marked not visible through
  `ghostty_surface_set_occlusion` (the flag is "visible": false pauses), so
  Ghostty stops drawing while their shells keep running. The flag is
  recomputed after a workspace switch, on a quake toggle, on occlusion changes
  and on key/main transitions.
- **Pointer:** Ghostty's mouse shape is honored (I-beam over the grid, hand
  over a URL while ⌘ is held, resize cursors over the scrollbar), and `mouse-hide-while-typing`
  hides the pointer until it moves.
- **Quake:** a borderless floating panel with its own scratch shell, toggled by
  IPC; it stays alive while hidden and is not part of the saved layout. It opens
  on the display under the pointer, using the display's visible frame
  (`TerminalQuakePlacement`). The panel carries an Accessibility identifier, so
  MakiDesk's window switcher leaves it out while the helper's main window stays
  listed.
- **Shortcut handover:** while the helper is frontmost, MakiDesk suspends its
  other global rows (and the peek hold key) and keeps only `⌃⌥O` and `⌃⌥Q`.
- **IPC startup:** the helper distinguishes an already-running instance from
  socket or permission failures. If integration cannot start, the terminal
  remains usable and explains that MakiDesk cannot connect.

## What is not there yet

- hooks for agents other than Claude Code and Codex; tmux control mode (L3).
- **IME composition** with a real input source; the code path exists and was not
  exercised. Drag selection, scrollback scrolling and links are the same kind of
  not-yet-verified surface; find runs through Ghostty's search and image paste
  exists, but neither was exercised on screen. The accessibility text area is
  covered by pure tests, but VoiceOver and a dictation tool have not been tried.
- Signing with the project identity and notarization for release, multi-display
  behaviour, energy and memory measurements.

## Engine provenance

`GhosttyKit.xcframework` is a prebuilt universal static xcframework published by
the cmux project from its Ghostty fork (Ghostty itself is MIT; the fork is an
MIT derivative). `scripts/fetch-ghosttykit.sh` pins:

- Ghostty commit `cb1ef7091cdef0b581ee2cbd83742b653253523e`
- build flavour `crashsubdir-cmux-crash-sentry-off-noi18n-v2`
- archive SHA-256 `413515af9e3739068f91bae98bc33fa1d89d4ea20b35d0fa96b317379bb17ae2`

After extraction, and for existing local copies, the fetch script adds the
`lib` prefix to static-library filenames where needed and updates the
xcframework plist. This fixes Xcode 26 SwiftPM's rejection of the archive's
macOS `ghostty-internal.a` filename without changing the engine binary.
`task terminal:build` and the bundle script run this preparation automatically;
before invoking SwiftPM directly, run `task terminal:fetch`.

The archive is about 129 MB, extracts to about 505 MB and is **not** committed
(`vendor/` is ignored). The helper binary is about 18 MB after dead stripping.
Before distribution, decide whether to keep depending on that release or build
GhosttyKit from upstream; the study lists this as a risk.

## Layout

- `MakiTerminalCore`: pure workspace/split model and `TerminalLayoutStore`;
  tested without AppKit or Ghostty.
- `MakiTerminal` (product `MakiDeskTerminal`): AppKit window, sidebar, split container, Ghostty host, IPC
  server.
- `../Packages/MakiShared`: message envelope, framing and socket path, the
  `makidesk` CLI path and the agent-hook merge, linked by both apps.

## A note on TCC and network prompts

With the user's normal login shell, macOS attributed the shell's startup file
access to the terminal app: a prompt for `~/Downloads` and a network prompt for
`api.github.com` appeared. With `--no-rcs` they disappear. They come from the
shell's rc files, not from libghostty. The real helper will have to explain
these prompts, because a terminal is the process responsible for whatever the
user's shell starts.
