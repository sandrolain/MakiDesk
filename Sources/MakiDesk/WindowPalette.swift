import AppKit
import Carbon.HIToolbox
import SwiftUI
import Observation

enum PaletteMode { case browse, search }

/// How the palette panel is laid out (T13).
enum PaletteLayout: Equatable {
    /// Fixed-size cards in a panel centred on the screen.
    case compact
    /// The grid grows to the visible frame (menu bar / Dock kept): more columns
    /// on a wide display, larger cards otherwise (T13).
    case fullScreen
}

/// Everything about the panel's geometry, computed from the layout mode so the
/// sizing code has a single source of truth (T13).
struct PaletteMetrics {
    let layout: PaletteLayout
    let columns: Int
    let rows: Int
    let cardWidth: CGFloat
    let cardHeight: CGFloat
    /// The preview box. Its width/height ratio is always the screen's own
    /// ratio, so a box is never an over-wide or over-tall ribbon (T15).
    let thumbnailWidth: CGFloat
    let thumbnailHeight: CGFloat
    let spacing: CGFloat
    let padding: CGFloat
    /// Room for the search field, the footer and, in search mode, the
    /// applications shelf (whichever apply).
    let chrome: CGFloat
    let fontSize: CGFloat
    let iconSize: CGFloat
    let badgeSize: CGFloat
    let badgeSymbolSize: CGFloat
    /// Size of the whole panel, already including padding and chrome.
    let panelSize: CGSize
    /// Width reserved for the groups side column (G3), already part of
    /// `panelSize`; zero when the column is hidden.
    let groupColumnWidth: CGFloat
    /// Width reserved for the actions column (T63) on the right, already part of
    /// `panelSize`.
    var actionColumnWidth: CGFloat = 0

    /// Corner radius of the panel's background, following the card scale.
    var panelCornerRadius: CGFloat { layout == .fullScreen ? 28 : 20 }

    /// Width of the grid of cards, without the panel padding.
    var gridWidth: CGFloat {
        CGFloat(columns) * cardWidth + CGFloat(max(0, columns - 1)) * spacing
    }

    /// Height of the grid of cards, without the panel padding and chrome.
    var gridHeight: CGFloat {
        CGFloat(rows) * cardHeight + CGFloat(max(0, rows - 1)) * spacing
    }

    /// Height left to the scrolling grid: the panel minus the search field /
    /// footer chrome. Full screen fills it, so a short grid can be centred.
    var gridAreaHeight: CGFloat { max(0, panelSize.height - chrome) }
}

/// The layout actions offered in the palette footer (T14), plus Focus (T17):
/// bring the ticked windows into use and put the rest away.
enum PaletteLayoutCommand { case tile, goldenSpiral, auto, content, focus }

/// How much of the user's *Max size* a card takes, by the number of windows in
/// the session (T57).
///
/// Off — the default — every count takes the full Max size, which is exactly the
/// layout before T57. On, one window gets the largest preview, two a little
/// smaller, and from nine windows on the smallest. The profile only scales
/// *down* from the user's cap, so the cap, the screen and the card floor still
/// win; it never makes a card larger than Max size.
enum PaletteCardScale {
    /// The smallest a card may get, whatever the count (the same floor the
    /// layout already applied).
    static let floor: CGFloat = 80

    /// Fraction of Max size for a session with `itemCount` windows. The scale
    /// changes only at 2, 3, 5 and 9 windows, so a window opening or closing
    /// moves it in steps instead of on every event.
    static func factor(for itemCount: Int) -> CGFloat {
        switch itemCount {
        case ...1: return 1
        case 2: return 0.95
        case 3...4: return 0.88
        case 5...8: return 0.78
        default: return 0.70
        }
    }

    /// The cap the layout should use: Max size when the setting is off, the
    /// scaled Max size when it is on, never below the card floor.
    static func maximumCardWidth(_ maximum: CGFloat, itemCount: Int,
                                 followsCount: Bool) -> CGFloat {
        guard followsCount else { return max(floor, maximum) }
        return max(floor, maximum * factor(for: max(0, itemCount)))
    }
}

/// Pure geometry for the palette panel: same inputs, same layout, so the
/// sizing can be tested without a screen (T13).
enum PaletteLayoutEngine {
    /// The most columns the grid can use, configured or automatic.
    static let maximumColumns = 8

    /// The automatic column count for the compact palette (2–4).
    static func automaticColumns(for itemCount: Int) -> Int {
        switch itemCount {
        case 0...4: return 2
        case 5...9: return 3
        default: return 4
        }
    }

    /// The columns actually used: the configured count (0 = automatic), never
    /// more than the windows available and never more than `maximum`.
    static func columns(configured: Int, itemCount: Int, maximum: Int = maximumColumns) -> Int {
        let wanted = configured > 0 ? configured : automaticColumns(for: itemCount)
        return max(1, min(wanted, max(1, min(itemCount, maximum))))
    }

    /// Metrics for `itemCount` cards in the given layout. `available` is the
    /// screen's visible frame size (menu bar and Dock already excluded),
    /// `columns` is the configured grid width (0 = automatic),
    /// `maxCardWidth` is the largest a card may get, in points, and
    /// `groupColumnWidth` reserves room for the groups side column (G3).
    /// `showsApplicationShelf` adds the installed-applications row that only
    /// search mode shows, so the panel is sized for the field it really has.
    ///
    /// One palette, one set of elements: the search field and the footer are
    /// always there, so the chrome they need is constant and the geometry does
    /// not depend on whether the palette is filtering or cycling.
    static func metrics(itemCount: Int, layout: PaletteLayout,
                        columns: Int, maxCardWidth: CGFloat,
                        available: CGSize, groupColumnWidth: CGFloat = 0,
                        actionColumnWidth: CGFloat = 0,
                        showsApplicationShelf: Bool = false,
                        sizeFollowsCount: Bool = false) -> PaletteMetrics {
        // The screen's own proportions drive the shape of every preview box, so
        // a box is never an over-wide or over-tall ribbon (T15).
        let aspect = max(0.5, available.width / max(1, available.height))
        let applicationShelf = showsApplicationShelf ? applicationShelfHeight(for: layout) : 0
        switch layout {
        case .compact:
            return compactMetrics(itemCount: itemCount,
                                  columns: columns, maxCardWidth: maxCardWidth,
                                  available: available, aspect: aspect,
                                  groupColumnWidth: groupColumnWidth,
                                  actionColumnWidth: actionColumnWidth,
                                  applicationShelf: applicationShelf,
                                  sizeFollowsCount: sizeFollowsCount)
        case .fullScreen:
            return fullScreenMetrics(itemCount: itemCount,
                                     columns: columns, maxCardWidth: maxCardWidth,
                                     available: available, aspect: aspect,
                                     groupColumnWidth: groupColumnWidth,
                                     actionColumnWidth: actionColumnWidth,
                                     applicationShelf: applicationShelf,
                                     sizeFollowsCount: sizeFollowsCount)
        }
    }

    /// Height reserved by the applications shelf under the search field.
    /// Full-screen cards scale their text, so their shelf gets a little more.
    static func applicationShelfHeight(for layout: PaletteLayout) -> CGFloat {
        layout == .fullScreen ? 112 : 92
    }

    /// One width for both side columns (G3, T63): the groups and the actions
    /// line up, and the grid gives the same room to either of them.
    static let sideColumnWidth: CGFloat = 196

    /// Width of the groups side column: room for the number, an optional name,
    /// the member count and the row's three commands.
    static let groupColumnWidth = sideColumnWidth

    /// Width of the actions column: a badge and its label on one line, and the
    /// layout buttons with their words.
    static let actionColumnWidth = sideColumnWidth
    /// The same column as a strip of badges and icons, used only when the words
    /// would push the cards under their floor. The commands never disappear.
    static let compactActionColumnWidth: CGFloat = 52

    /// Height taken by the two text lines and the spacing between them, for a
    /// given font size. Kept here so the card and the grid maths agree.
    static func textBlockHeight(fontSize: CGFloat) -> CGFloat {
        fontSize * 2.22 + 8 * (fontSize / 12)
    }

    /// The default panel. Preview boxes keep the screen's proportions (T15).
    private static func compactMetrics(itemCount: Int,
                                       columns configuredColumns: Int,
                                       maxCardWidth: CGFloat,
                                       available: CGSize,
                                       aspect: CGFloat,
                                       groupColumnWidth: CGFloat,
                                       actionColumnWidth: CGFloat,
                                       applicationShelf: CGFloat,
                                       sizeFollowsCount: Bool) -> PaletteMetrics {
        let columns = PaletteLayoutEngine.columns(configured: configuredColumns, itemCount: itemCount)
        let rows = max(1, Int(ceil(Double(max(1, itemCount)) / Double(columns))))
        // Room for the search field (about 68 pt) and, in search mode, the
        // applications shelf. The footer is gone: its keys and commands moved
        // to the side column (T63).
        let chrome: CGFloat = 84 + applicationShelf
        let spacing: CGFloat = 16
        let padding: CGFloat = 20
        let fontSize: CGFloat = 12
        let cardPadding: CGFloat = 10
        let maxPanelWidth = min(1400, max(available.width, 600))
        let maxPanelHeight = min(900, max(available.height, 400))
        // The actions column keeps its words until they would push the cards
        // under their floor: then it becomes the icon strip (T63).
        var actionWidth = actionColumnWidth
        if actionWidth > 0 {
            let withWords = CGFloat(columns) * PaletteCardScale.floor + 2 * padding
                + CGFloat(columns - 1) * spacing + groupColumnWidth + actionWidth
            if withWords > maxPanelWidth { actionWidth = compactActionColumnWidth }
        }

        // The wanted size, shrunk only as far as needed to make the configured
        // columns fit the screen's width (T15); the groups column takes its
        // width off the cards, never off the screen edge.
        let fitCardWidth = (maxPanelWidth - groupColumnWidth - actionWidth
            - 2 * padding - CGFloat(columns - 1) * spacing) / CGFloat(columns)
        let cardCap = PaletteCardScale.maximumCardWidth(maxCardWidth, itemCount: itemCount,
                                                        followsCount: sizeFollowsCount)
        let cardWidth = max(PaletteCardScale.floor, min(cardCap, fitCardWidth))

        let thumbnailWidth = max(60, cardWidth - 2 * cardPadding)
        let thumbnailHeight = thumbnailWidth / aspect
        let cardHeight = thumbnailHeight + 2 * cardPadding + textBlockHeight(fontSize: fontSize)

        let width = CGFloat(columns) * cardWidth + 2 * padding + CGFloat(columns - 1) * spacing
            + groupColumnWidth + actionWidth
        let height = min(CGFloat(rows) * cardHeight + 2 * padding + CGFloat(rows - 1) * spacing + chrome,
                         maxPanelHeight)
        return PaletteMetrics(
            layout: .compact, columns: columns, rows: rows,
            cardWidth: cardWidth, cardHeight: cardHeight,
            thumbnailWidth: thumbnailWidth, thumbnailHeight: thumbnailHeight,
            spacing: spacing, padding: padding, chrome: chrome,
            fontSize: fontSize, iconSize: 30, badgeSize: 22,
            badgeSymbolSize: 11,
            panelSize: CGSize(width: width, height: height),
            groupColumnWidth: groupColumnWidth,
            actionColumnWidth: actionWidth
        )
    }

    /// The full-screen grid uses the same sizing as the compact palette: a card
    /// is as wide as its cell allows, up to `maxCardWidth`, and the preview keeps
    /// the screen's proportions. The extra room therefore buys more columns at
    /// the windowed size, or bigger cards when `maxCardWidth` allows. A grid that
    /// fits the height is preferred, but the cards never shrink below the
    /// windowed size to make it fit.
    private static func fullScreenMetrics(itemCount: Int,
                                          columns configuredColumns: Int,
                                          maxCardWidth: CGFloat,
                                          available: CGSize,
                                          aspect: CGFloat,
                                          groupColumnWidth: CGFloat,
                                          actionColumnWidth: CGFloat,
                                          applicationShelf: CGFloat,
                                          sizeFollowsCount: Bool) -> PaletteMetrics {
        let compact = compactMetrics(itemCount: itemCount, columns: configuredColumns,
                                     maxCardWidth: maxCardWidth, available: available,
                                     aspect: aspect, groupColumnWidth: groupColumnWidth,
                                     actionColumnWidth: actionColumnWidth,
                                     applicationShelf: 0,
                                     sizeFollowsCount: sizeFollowsCount)
        let cardCap = PaletteCardScale.maximumCardWidth(maxCardWidth, itemCount: itemCount,
                                                        followsCount: sizeFollowsCount)
        let columns = configuredColumns > 0
            ? PaletteLayoutEngine.columns(configured: configuredColumns, itemCount: itemCount)
            : automaticFullScreenColumns(itemCount: itemCount, maxCardWidth: cardCap,
                                         available: available, aspect: aspect,
                                         groupColumnWidth: groupColumnWidth,
                                         actionColumnWidth: actionColumnWidth,
                                         applicationShelf: applicationShelf,
                                         minimumCardWidth: compact.cardWidth,
                                         minimumGridWidth: compact.gridWidth)
        let cell = fullScreenCell(itemCount: itemCount, columns: columns,
                                  maxCardWidth: cardCap, available: available,
                                  aspect: aspect, groupColumnWidth: groupColumnWidth,
                                  actionColumnWidth: actionColumnWidth)
        return PaletteMetrics(
            layout: .fullScreen, columns: cell.columns, rows: cell.rows,
            cardWidth: cell.cardWidth, cardHeight: cell.cardHeight,
            thumbnailWidth: cell.thumbnailWidth, thumbnailHeight: cell.thumbnailHeight,
            spacing: fullScreenSpacing, padding: fullScreenPadding,
            chrome: fullScreenChrome + applicationShelf,
            fontSize: cell.fontSize, iconSize: 30 * (cell.fontSize / 12),
            badgeSize: 22 * (cell.fontSize / 12), badgeSymbolSize: 11 * (cell.fontSize / 12),
            panelSize: CGSize(width: max(600, available.width), height: max(400, available.height)),
            groupColumnWidth: groupColumnWidth,
            actionColumnWidth: actionColumnWidth
        )
    }

    // MARK: - Full-screen grid

    private static let fullScreenPadding: CGFloat = 40
    private static let fullScreenSpacing: CGFloat = 24
    /// Room for the search field, which grows with the font. The footer became
    /// the side column (T63).
    private static let fullScreenChrome: CGFloat = 134
    /// The divider between the groups column and the grid.
    private static let fullScreenDividerWidth: CGFloat = 1

    /// Card geometry for one candidate column count. The automatic choice
    /// compares candidates through this, so both use the same formulas.
    private struct FullScreenCell {
        let columns: Int
        let rows: Int
        let fontSize: CGFloat
        let cardWidth: CGFloat
        let cardHeight: CGFloat
        let thumbnailWidth: CGFloat
        let thumbnailHeight: CGFloat
    }

    private static func fullScreenCell(itemCount: Int,
                                       columns: Int,
                                       maxCardWidth: CGFloat,
                                       available: CGSize,
                                       aspect: CGFloat,
                                       groupColumnWidth: CGFloat,
                                       actionColumnWidth: CGFloat) -> FullScreenCell {
        let count = max(1, itemCount)
        let rows = (count + columns - 1) / columns
        let cellWidth = (available.width - groupColumnWidth - actionColumnWidth
            - 2 * fullScreenDividerWidth - 2 * fullScreenPadding
            - CGFloat(columns - 1) * fullScreenSpacing) / CGFloat(columns)

        // A gentle font grow: the box, not the text, takes most of the extra
        // room, so enlarging the layout grows the previews first.
        let fontSize = min(20, max(13, 10 + cellWidth / 120))
        let cardPadding = 10 * (fontSize / 12)
        let text = textBlockHeight(fontSize: fontSize)

        // Width decides the card, exactly as in the windowed palette: never
        // wider than the user's maximum, never wider than the cell.
        let cardWidth = max(PaletteCardScale.floor, min(cellWidth, maxCardWidth))
        let thumbnailWidth = max(60, cardWidth - 2 * cardPadding)
        let thumbnailHeight = thumbnailWidth / aspect
        return FullScreenCell(
            columns: columns, rows: rows, fontSize: fontSize,
            cardWidth: cardWidth,
            cardHeight: thumbnailHeight + 2 * cardPadding + text,
            thumbnailWidth: thumbnailWidth, thumbnailHeight: thumbnailHeight
        )
    }

    /// The automatic full-screen column count. The grid never uses cards smaller
    /// than the windowed palette's and never a narrower grid, so the larger
    /// canvas cannot shrink the palette. Among those candidates a grid that fits
    /// the height wins, then the one leaving the fewest empty slots.
    private static func automaticFullScreenColumns(itemCount: Int,
                                                   maxCardWidth: CGFloat,
                                                   available: CGSize,
                                                   aspect: CGFloat,
                                                   groupColumnWidth: CGFloat,
                                                   actionColumnWidth: CGFloat,
                                                   applicationShelf: CGFloat,
                                                   minimumCardWidth: CGFloat,
                                                   minimumGridWidth: CGFloat) -> Int {
        let limit = max(1, min(itemCount, maximumColumns))
        let candidates = (1...limit).map { columns in
            fullScreenCell(itemCount: itemCount, columns: columns, maxCardWidth: maxCardWidth,
                           available: available, aspect: aspect,
                           groupColumnWidth: groupColumnWidth,
                           actionColumnWidth: actionColumnWidth)
        }
        func gridWidth(_ cell: FullScreenCell) -> CGFloat {
            CGFloat(cell.columns) * cell.cardWidth
                + CGFloat(max(0, cell.columns - 1)) * fullScreenSpacing
        }
        func gridHeight(_ cell: FullScreenCell) -> CGFloat {
            CGFloat(cell.rows) * cell.cardHeight
                + CGFloat(max(0, cell.rows - 1)) * fullScreenSpacing
        }
        // Only a grid that fits the width is usable: both columns and their
        // one-point dividers are already taken by the layout.
        let fitting = candidates.filter { cell in
            gridWidth(cell) + 2 * fullScreenPadding + groupColumnWidth + actionColumnWidth
                + 2 * fullScreenDividerWidth <= available.width + 0.5
        }
        guard !fitting.isEmpty else { return 1 }

        // The windowed card size is a floor unless the display cannot hold it.
        // A few points of slack cover the larger full-screen padding and font,
        // so the windowed layout still counts as "the same size".
        let widest = fitting.map(\.cardWidth).max() ?? 0
        let sized = fitting.filter { $0.cardWidth >= min(widest, minimumCardWidth) * 0.95 }
        let wideEnough = sized.filter { gridWidth($0) >= minimumGridWidth * 0.98 }
        let sizedPool = wideEnough.isEmpty ? sized : wideEnough
        let fittingHeight = sizedPool.filter {
            gridHeight($0) + 2 * fullScreenPadding + fullScreenChrome + applicationShelf
                <= available.height + 0.5
        }
        let pool = fittingHeight.isEmpty ? sizedPool : fittingHeight

        let count = max(1, itemCount)
        let best = pool.max { lhs, rhs in
            let leftEmpty = lhs.columns * lhs.rows - count
            let rightEmpty = rhs.columns * rhs.rows - count
            if leftEmpty != rightEmpty { return leftEmpty > rightEmpty }
            return lhs.columns < rhs.columns
        }
        return best?.columns ?? 1
    }
}

/// One row of the palette's groups column (G3): enough to show the number, an
/// optional name, the saved member count and the global shortcut, and to drive
/// the group's recall/reset.
struct PaletteGroupRow: Identifiable, Equatable {
    let slot: Int
    let name: String?
    /// Saved members, whether or not they are on screen right now.
    let memberCount: Int
    /// Whether this group is the one on screen right now: its scene is the one
    /// that cleared the desktop (T15).
    var isOnScreen: Bool = false

    var id: Int { slot }

    var displayName: String {
        if let name, !name.isEmpty { return name }
        return "Group \(slot)"
    }
}

/// What the groups column shows and how wide it is (T55). Pure, so the rule can
/// be checked without opening the palette.
enum PaletteGroupVisibility {
    /// Width the column takes off the grid. Zero means no column and no divider.
    static func columnWidth(showsGroups: Bool) -> CGFloat {
        showsGroups ? PaletteLayoutEngine.groupColumnWidth : 0
    }

    /// The rows to list. Hiding empty groups is a filter, not a smaller table:
    /// the full nine stay available to the shortcuts and the footer.
    static func rows(_ rows: [PaletteGroupRow], showsEmpty: Bool) -> [PaletteGroupRow] {
        showsEmpty ? rows : rows.filter { $0.memberCount > 0 }
    }

    /// Badges on the cards. They belong to the column, so they go with it.
    static func badges(_ slots: [Int], showsGroups: Bool) -> [Int] {
        showsGroups ? slots : []
    }
}

/// Shared state of the window palette.
@Observable
final class PaletteModel {
    var items: [ActionableWindow] = []
    var previews: [String: NSImage] = [:]
    var query = ""
    var selection = 0
    var mode: PaletteMode = .browse
    var theme: PaletteTheme = PaletteTheme.all[0]
    var animationsEnabled = true
    var animationDuration = 0.22
    var showPreview = true
    var columns = 3
    var opacity: Double = 0.9
    /// Whether cards carry the per-app tint (T12).
    var tintedCards = true
    /// Panel geometry; drives the whole view (T13).
    var metrics = PaletteMetrics(layout: .compact, columns: 3, rows: 2, cardWidth: 250,
                                 cardHeight: 196, thumbnailWidth: 230, thumbnailHeight: 144,
                                 spacing: 16, padding: 20, chrome: 100, fontSize: 12,
                                 iconSize: 30, badgeSize: 22, badgeSymbolSize: 11,
                                 panelSize: CGSize(width: 560, height: 560),
                                 groupColumnWidth: 0)
    /// Ticked cards. The ticks are the group being edited: they are empty
    /// outside group editing and follow the group's live members inside it.
    var selectedIDs: Set<String> = []
    /// Windows in the focus dim's keep-sharp set (T62), drawn with an eye badge
    /// so the veil's own selection is visible while picking it.
    var veilIDs: Set<String> = []
    /// Bumped when the search field should take focus (Opt+Space only).
    var focusToken = 0
    /// The nine groups, as the side column shows them (G3).
    var groupRows: [PaletteGroupRow] = []
    /// Whether the groups column and the card badges are shown (T55): a view
    /// choice, because the groups themselves keep working.
    var showsGroups = true
    /// Whether the column lists groups with no members (T55).
    var showsEmptyGroups = true
    /// The group currently being edited from the column. While it is set the
    /// ticked cards *are* the group's members.
    var selectedGroupSlot: Int?
    /// A group whose Reset is waiting for its second, confirming press (G3).
    var groupPendingReset: Int?
    /// Group numbers each visible window belongs to, keyed by window id: the
    /// badges drawn on the thumbnails.
    var groupBadges: [String: [Int]] = [:]
    var isLoadingWindows = false
    /// Installed applications, published by `ApplicationCatalog` while the
    /// palette is searching. Only names and bundle metadata, no file handles.
    var applications: [InstalledApplication] = []
    /// Icons loaded lazily for the visible matches, keyed by bundle path.
    var applicationIcons: [String: NSImage] = [:]
    /// The highlighted row in the applications shelf; nil means the window grid
    /// owns the selection. The two selections are never active at once.
    var appSelection: Int?
    /// The calculation chip is selected (U1). Exclusive with `appSelection`;
    /// the chip is the first item of the same shelf.
    var calculationSelected = false
    /// The expression under the field, when the query is one.
    var calculation: PaletteCalculation?
    var isLoadingApplications = false

    var filtered: [ActionableWindow] {
        guard !query.isEmpty else { return items }
        let needle = query.lowercased()
        return items.filter {
            $0.title.lowercased().contains(needle) || $0.appName.lowercased().contains(needle)
        }
    }

    /// Recent use, read when the palette opens: the shelf then opens on the
    /// applications actually opened instead of an alphabetical list (R12).
    var applicationUsage: [String: ApplicationUsage] = [:]

    /// Applications the shelf shows, capped for it: recent use first on an
    /// empty field, the usual ranking once something is typed. Search mode
    /// only: browse mode keeps the panel focused on windows.
    var matchingApplications: [InstalledApplication] {
        guard mode == .search else { return [] }
        return ApplicationSearch.launcherResults(applications, query: query,
                                                 usage: applicationUsage,
                                                 limit: ApplicationSearch.defaultLimit)
    }
}

/// One palette for both Opt+Tab (browse) and Opt+Space (search): a grid of live
/// previews, navigable with the keyboard or the mouse. The filter field only
/// exists in search mode — with Opt+Tab the user holds Option to keep cycling,
/// so a text field would be meaningless (E1).
@MainActor
final class WindowPalette {
    static let shared = WindowPalette()

    private var panel: PalettePanel?
    private var hosting: NSHostingView<PaletteView>?
    private var monitor: Any?
    /// Re-captures the thumbnails at a steady pace while the palette is open.
    private var refreshTimer: Timer?
    /// Set after ⌥Q/⌥M so releasing Option does not then activate (and, for a
    /// just-minimised window, immediately un-minimise) the selection.
    private var suppressReleaseActivation = false
    private var pendingReleaseActivation = false
    private var loadGeneration = 0
    private var previewGeneration = 0
    /// Keep the opening display across key presses and async inventory updates.
    private var presentationDisplayID: CGDirectDisplayID?
    private var originWindowID: String?
    private var openedBackwards = false
    /// The modifiers of the switcher shortcuts used in this session; releasing
    /// all of them accepts the selection.
    private var holdModifiers = 0
    private var pendingBrowseSteps = 0
    private var previewCosts: [String: Int] = [:]
    private var previewDimensions: [String: CGFloat] = [:]
    /// The palette's share of `CaptureBudget` (R06).
    private static let previewByteLimit = CaptureBudget.paletteBytes
    private var visiblePreviewIDs = Set<String>()
    private var pendingPreviewLoad: DispatchWorkItem?
    @ObservationIgnored private weak var store: WorkspaceStore?
    let model = PaletteModel()

    /// Where the pointer was when hover last counted — or when the keyboard last
    /// moved the selection. A card may take the selection from the pointer only
    /// if the pointer actually moved since then (T28).
    private var hoverAnchor: CGPoint = .zero

    var isVisible: Bool { panel?.isVisible ?? false }

    /// Pushes the current store settings into the open palette (theme, tint,
    /// layout mode) without re-scanning the windows; used by Settings so a
    /// change is visible immediately.
    func applySettings(from store: WorkspaceStore) {
        model.theme = store.theme
        model.animationsEnabled = store.effectiveAnimationsEnabled
        model.animationDuration = store.animationDuration
        model.showPreview = store.showPreview
        model.opacity = store.paletteOpacity
        model.tintedCards = store.paletteTintedCards
        model.showsGroups = store.showGroupsInPalette
        model.showsEmptyGroups = store.showEmptyGroupsInPalette
        refreshGroupState()
        guard isVisible, let panel else { return }
        updateLayout(in: panel, store: store, rescan: true)
    }

    func show(store: WorkspaceStore, mode: PaletteMode, backwards: Bool = false) {
        self.store = store
        model.theme = store.theme
        model.animationsEnabled = store.effectiveAnimationsEnabled
        model.animationDuration = store.animationDuration
        model.showPreview = store.showPreview
        model.opacity = store.paletteOpacity
        model.tintedCards = store.paletteTintedCards
        model.showsGroups = store.showGroupsInPalette
        model.showsEmptyGroups = store.showEmptyGroupsInPalette
        suppressReleaseActivation = false
        pendingReleaseActivation = false

        let wasVisible = isVisible
        if !wasVisible {
            // Timed from here to the first image that arrives, which is what
            // "is the palette usable" means in practice (R11).
            openStartedAt = DispatchTime.now().uptimeNanoseconds
            loggedFirstImage = false
            selectPresentationScreen(store.paletteScreenLocation)
            originWindowID = store.mostRecentFocusedWindowID
            openedBackwards = backwards
            pendingBrowseSteps = 0
        }
        if mode == .browse {
            let held = Self.holdModifiers(for: store.shortcutBindings, backwards: backwards)
            holdModifiers = wasVisible && model.mode == .browse ? holdModifiers | held : held
        }
        let previousMode = model.mode
        let previousID = model.selection < model.filtered.count ? model.filtered[model.selection].id : nil
        // Opening under a still cursor must not move the selection (T28).
        hoverAnchor = NSEvent.mouseLocation
        if !wasVisible || previousMode != mode {
            model.appSelection = nil
            model.calculationSelected = false
            model.calculation = nil
        }

        // Cycling with ⌥Tab re-enters `show` on every key press. Only a new open
        // or mode change requests a refresh; the latest published snapshot is
        // shown immediately while the refresh runs off the event path.
        let needsRefresh = !wasVisible || previousMode != mode
        if needsRefresh {
            let ordered = store.orderedWindowsForPalette(store.cachedActionableWindows())
            model.items = wasVisible ? orderedForSession(ordered) : ordered
            model.isLoadingWindows = true
        }
        // Search can stay open with applications even when no window matches;
        // browse is a window switcher and closes when there is nothing to show.
        if mode == .browse, model.items.isEmpty, !needsRefresh, !model.isLoadingWindows {
            hide()
            return
        }
        pruneSelection()

        // The column is shown in both modes, so a group being edited stays
        // selected and ticked between them; the badges always follow the
        // current window list.
        refreshGroupState()
        if model.selectedGroupSlot != nil { syncGroupTicks() }

        model.mode = mode
        if mode == .browse || !wasVisible { model.query = "" }

        if !wasVisible {
            model.selection = mode == .browse ? initialBrowseSelection() : 0
        } else if previousMode != mode {
            model.selection = 0
        } else {
            if let previousID, let index = model.filtered.firstIndex(where: { $0.id == previousID }) {
                model.selection = index
            } else {
                model.selection = min(model.selection, model.filtered.count - 1)
            }
            move(backwards ? -1 : 1)
        }

        model.selection = min(max(model.selection, 0), max(0, model.filtered.count - 1))

        let panel = self.panel ?? makePanel(size: .zero)
        self.panel = panel
        // Compute the geometry first so previews are captured at the right
        // resolution for the layout about to be shown (full screen captures
        // larger images).
        updateLayout(in: panel, store: store, rescan: false)
        loadPreviews(for: model.items, refresh: !wasVisible)
        if mode == .search { loadApplications() }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        if mode == .search { requestSearchFocus() }
        // Nothing holds the keyboard in browse mode: the panel is key now, and
        // AppKit would otherwise hand the focus to the search field (T29).
        if mode == .browse { panel.makeFirstResponder(nil) }
        installMonitor()
        startRefreshTimer()
        highlightSelection()
        if needsRefresh {
            loadGeneration += 1
            let generation = loadGeneration
            WindowIndex.shared.refreshAsync { [weak self, weak store] _ in
                guard let self, let store, self.isVisible, self.loadGeneration == generation else { return }
                let previousID = self.selectedWindow()?.id
                let wasWaitingForRelease = self.pendingReleaseActivation
                let refreshed = self.orderedForSession(
                    store.orderedWindowsForPalette(store.cachedActionableWindows()))
                self.model.items = refreshed
                self.model.isLoadingWindows = false
                guard !refreshed.isEmpty || self.model.mode == .search else { self.hide(); return }
                self.pruneSelection()
                if let previousID, let index = self.model.filtered.firstIndex(where: { $0.id == previousID }) {
                    self.model.selection = index
                } else {
                    self.model.selection = self.model.mode == .browse ? self.initialBrowseSelection() : 0
                }
                self.reconcileApplicationSelection()
                self.refreshGroupState()
                self.updateLayout(in: panel, store: store, rescan: false)
                self.loadPreviews(for: refreshed, refresh: false)
                self.highlightSelection()
                if wasWaitingForRelease {
                    self.pendingReleaseActivation = false
                    self.activateSelection()
                }
            }
        }
    }

    /// Recomputes the panel geometry for the current layout mode, resizes the
    /// panel (full screen: exactly the visible frame) and re-centres it.
    private func updateLayout(in panel: NSWindow, store: WorkspaceStore, rescan: Bool) {
        let layout: PaletteLayout = store.paletteFullScreen ? .fullScreen : .compact
        let screen = presentationScreen
        let available = screen?.visibleFrame.size
            ?? CGSize(width: 1440, height: 900)
        // The column is shown in both modes, so when it is on it takes its width
        // off the grid area; the search field and the footer are always there
        // too, so the chrome is the same whichever mode the palette is in (T55).
        let groupColumnWidth = PaletteGroupVisibility.columnWidth(showsGroups: model.showsGroups)
        let metrics = PaletteLayoutEngine.metrics(
            itemCount: model.items.count,
            layout: layout,
            columns: store.paletteColumns,
            maxCardWidth: CGFloat(store.paletteMaxCardWidth),
            available: available,
            groupColumnWidth: groupColumnWidth,
            actionColumnWidth: PaletteLayoutEngine.actionColumnWidth,
            showsApplicationShelf: model.mode == .search,
            sizeFollowsCount: store.paletteCardSizeFollowsCount
        )
        model.metrics = metrics
        model.columns = metrics.columns

        if layout == .fullScreen {
            panel.hasShadow = false
        } else {
            panel.hasShadow = true
        }
        panel.setContentSize(metrics.panelSize)
        hosting?.frame = CGRect(origin: .zero, size: metrics.panelSize)
        if hosting == nil {
            let hosting = NSHostingView(rootView: PaletteView(
                model: model,
                onActivate: { [weak self] id in self?.activate(id) },
                onClose: { [weak self] in self?.hide() },
                onLayoutCommand: { [weak self] command in self?.applyLayout(command) },
                onFocusSearch: { [weak self] in self?.enterSearch() },
                onSelectGroup: { [weak self] slot in self?.selectGroup(slot) },
                onRecallGroup: { [weak self] slot in self?.recallGroupFromColumn(slot) },
                onResetGroup: { [weak self] slot in self?.requestGroupReset(slot) },
                onToggleGroupMember: { [weak self] id in self?.toggleGroupMember(id) },
                onToggleVeilWindow: { [weak self] id in self?.toggleVeilWindow(id) },
                onHoverCard: { [weak self] index in self?.pointerHovered(index) },
                onHoverApplication: { [weak self] index in self?.pointerHoveredApplication(index) },
                onActivateCalculation: { [weak self] in self?.copySelectedCalculation() },
                onHoverCalculation: { [weak self] in self?.pointerHoveredCalculation() },
                onLaunchApplication: { [weak self] id in self?.launchApplication(id) },
                onApplicationIconNeeded: { [weak self] id in self?.loadApplicationIcon(id) },
                onQueryChange: { [weak self] in self?.queryChanged() },
                onCardVisibility: { [weak self] id, visible in self?.cardVisibilityChanged(id, visible: visible) }
            ))
            hosting.frame = CGRect(origin: .zero, size: metrics.panelSize)
            panel.contentView = hosting
            self.hosting = hosting
        }
        place(panel, store: store, layout: layout, screen: screen)
        if rescan { loadPreviews(for: model.items, refresh: true) }
    }

    func hide() { hide(afterChoosing: nil) }

    /// `chosen` is the window the user activated from the switcher, if any: the
    /// focus dim brings its picked set forward *under* it instead of over it
    /// (T62).
    private func hide(afterChoosing chosen: ActionableWindow?) {
        loadGeneration += 1
        previewGeneration += 1
        pendingReleaseActivation = false
        model.isLoadingWindows = false
        // Leaving the palette ends the group-editing mode: the ticks belong to
        // the group, so the next open starts with none.
        deselectGroup()
        model.groupPendingReset = nil
        removeMonitor()
        stopRefreshTimer()
        model.query = ""
        model.appSelection = nil
        model.calculationSelected = false
        model.calculation = nil
        model.isLoadingApplications = false
        // The inventory is small value data and stays in the catalog, but the
        // icons are NSImages: drop them at this lifetime boundary.
        model.applicationIcons.removeAll()
        panel?.orderOut(nil)
        // The focus dim may have been waiting for the picks: now that the
        // switcher is out, the picked windows can be brought forward (T62).
        FocusDimController.shared.paletteDidHide(choosing: chosen)
        MainActor.assumeIsolated { WindowCapture.cancelPaletteCapture() }
        model.previews.removeAll()
        previewCosts.removeAll()
        previewDimensions.removeAll()
        visiblePreviewIDs.removeAll()
        pendingPreviewLoad?.cancel()
        pendingPreviewLoad = nil
    }

    /// Handles the ⌥Space hot key when the palette is already open. Carbon
    /// consumes that combination system-wide, so the palette's local monitor
    /// never sees the key event — and therefore never gets to run its own space
    /// key. In browse mode the press turns the open palette into a search: the
    /// field takes the focus and releasing ⌥ no longer picks a window. Already
    /// searching, it steps to the next result, as it always did.
    func handleSpaceHotKey() {
        guard isVisible else { return }
        guard let store else { return }
        guard model.mode == .browse else {
            show(store: store, mode: .search)
            return
        }
        enterSearch()
    }

    /// Moves the open palette into search mode: the field takes the focus, what
    /// is typed filters, and releasing ⌥ leaves the panel open instead of
    /// activating the highlighted window. Nothing is re-scanned — the list and
    /// the thumbnails are the ones already on screen.
    func enterSearch() {
        guard isVisible, model.mode != .search else { return }
        model.mode = .search
        model.query = ""
        model.selection = 0
        model.appSelection = nil
        model.calculationSelected = false
        model.calculation = nil
        loadApplications()
        if let store, let panel { updateLayout(in: panel, store: store, rescan: false) }
        requestSearchFocus()
    }

    /// SwiftUI can receive a focus change before this nonactivating panel has
    /// become key. Publish the request on the next main-loop turn, after the
    /// panel activation above has had a chance to complete.
    private func requestSearchFocus() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isVisible, self.model.mode == .search else { return }
            self.model.focusToken += 1
        }
    }

    /// Loads previews asynchronously off the main thread, delivering each image
    /// as it is ready. No full-desktop scan, no main-thread block (B1).
    ///
    /// The last thumbnails are kept in memory: opening the palette shows them
    /// immediately and only replaces them as fresh captures arrive, so the grid
    /// never blinks empty. `refresh` re-captures every window (bypassing the
    /// capture cache) and is used when the palette opens and on the periodic
    /// timer; while cycling only the missing previews are requested.
    private func loadPreviews(for items: [ActionableWindow], refresh: Bool) {
        guard model.showPreview else {
            if !model.previews.isEmpty { model.previews = [:] }
            previewCosts.removeAll()
            previewDimensions.removeAll()
            MainActor.assumeIsolated { WindowCapture.cancelPaletteCapture() }
            return
        }
        // Drop previews of windows that no longer exist, keep the rest.
        let liveIDs = Set(items.map(\.id))
        model.previews = model.previews.filter { liveIDs.contains($0.key) }
        previewCosts = previewCosts.filter { liveIDs.contains($0.key) }
        previewDimensions = previewDimensions.filter { liveIDs.contains($0.key) }
        let maxDimension = previewMaxDimension
        let selectedID = selectedWindow()?.id
        // Selection first; other requests preserve the stable visual order.
        let eligible = visiblePreviewIDs.isEmpty ? Set(items.prefix(12).map(\.id)) : visiblePreviewIDs
        let prioritized = items.filter { eligible.contains($0.id) || $0.id == selectedID }
            .sorted { $0.id == selectedID && $1.id != selectedID }
        let requests = prioritized.compactMap { window -> WindowCapture.Request? in
            guard let id = window.windowID else { return nil }
            if !refresh, model.previews[window.id] != nil,
               previewDimensions[window.id] == maxDimension { return nil }
            return WindowCapture.Request(key: window.id, windowID: id)
        }
        guard !requests.isEmpty else { return }
        let generation = previewGeneration
        // Full-screen cards are much larger: capture at a higher resolution so
        // the same image is not upscaled into a big thumbnail.
        MainActor.assumeIsolated { [weak self] in
            guard let self, self.previewGeneration == generation else { return }
            WindowCapture.capture(requests, maxDimension: maxDimension, force: refresh) { [weak self] key, image in
                guard let self, self.isVisible, self.model.showPreview, self.previewGeneration == generation,
                      self.previewMaxDimension == maxDimension,
                      self.model.items.contains(where: { $0.id == key }) else { return }
                self.model.previews[key] = image
                self.previewDimensions[key] = maxDimension
                self.previewCosts[key] = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
                    .map { $0.bytesPerRow * $0.height } ?? 0
                self.trimPreviews(protecting: self.selectedWindow()?.id)
                if self.loggedFirstImage == false, let started = self.openStartedAt {
                    self.loggedFirstImage = true
                    let ms = (DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
                    MakiLog.palette.notice("first image after \(ms, privacy: .public) ms")
                }
            }
        }
    }

    /// When the current open started and whether its first image has been
    /// timed yet (R11).
    private var openStartedAt: UInt64?
    private var loggedFirstImage = false

    private var previewMaxDimension: CGFloat {
        let limit: CGFloat = model.metrics.layout == .fullScreen ? 1280 : 640
        return min(limit, max(160, (model.metrics.thumbnailWidth * (presentationScreen?.backingScaleFactor ?? 2)).rounded()))
    }

    private func cardVisibilityChanged(_ id: String, visible: Bool) {
        if visible { visiblePreviewIDs.insert(id) } else { visiblePreviewIDs.remove(id) }
        pendingPreviewLoad?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isVisible else { return }
            self.loadPreviews(for: self.model.items, refresh: false)
        }
        pendingPreviewLoad = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: work)
    }

    private func trimPreviews(protecting selectedID: String?) {
        var bytes = previewCosts.values.reduce(0, +)
        for window in model.items.reversed() where bytes > Self.previewByteLimit && window.id != selectedID {
            bytes -= previewCosts.removeValue(forKey: window.id) ?? 0
            previewDimensions[window.id] = nil
            model.previews[window.id] = nil
        }
        if bytes > Self.previewByteLimit, let selectedID {
            model.previews[selectedID] = nil
            previewCosts[selectedID] = nil
            previewDimensions[selectedID] = nil
        }
    }

    /// Starts the periodic thumbnail refresh, once per visible session.
    private func startRefreshTimer() {
        guard refreshTimer == nil else { return }
        let timer = Timer(timeInterval: Self.refreshInterval, repeats: true) { [weak self] _ in
            // Added to RunLoop.main below: the refresh reads and publishes UI
            // state, including palette previews, on the main actor.
            MainActor.assumeIsolated {
                guard let self, self.isVisible else { return }
                self.loadPreviews(for: self.model.items, refresh: true)
                // The index is updated by AX notifications and resize commands.
                // Read its published snapshot only; never make the timer perform
                // a synchronous system-wide discovery while the panel is visible.
                self.refreshWindowSnapshot()
                // Keep the column and the badges live while the palette is open, so
                // a member added or removed with the global shortcuts (or a digit)
                // shows up here too.
                self.refreshGroupState()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    private func refreshWindowSnapshot() {
        guard let store else { return }
        let refreshed = orderedForSession(store.orderedWindowsForPalette(store.cachedActionableWindows()))
        let oldIDs = model.items.map(\.id)
        let newIDs = refreshed.map(\.id)
        let contentUnchanged = oldIDs == newIDs && zip(model.items, refreshed).allSatisfy { old, new in
            old.title == new.title && old.frame == new.frame && old.minimized == new.minimized
        }
        guard !contentUnchanged else { return }

        let selectedID = selectedWindow()?.id
        model.items = refreshed
        guard !refreshed.isEmpty || model.mode == .search else { hide(); return }
        pruneSelection()
        if let selectedID, let index = model.filtered.firstIndex(where: { $0.id == selectedID }) {
            model.selection = index
        } else {
            model.selection = min(model.selection, max(0, model.filtered.count - 1))
        }
        reconcileApplicationSelection()
        refreshGroupState()
        if model.selectedGroupSlot != nil { syncGroupTicks() }
        updateLayout(in: panel ?? makePanel(size: .zero), store: store, rescan: false)
        loadPreviews(for: refreshed, refresh: false)
        highlightSelection()
    }

    private func stopRefreshTimer() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    /// How often the thumbnails are re-captured while the palette is open.
    private static let refreshInterval: TimeInterval = 2

    /// The calculation chip is the first item of the shelf, before the
    /// applications; nil means the window grid owns the selection (U1).
    private var shelfCalculationIsPresent: Bool {
        model.mode == .search && model.calculation != nil
    }

    private var shelfItemCount: Int {
        (shelfCalculationIsPresent ? 1 : 0) + model.matchingApplications.count
    }

    private var shelfPosition: Int? {
        if model.calculationSelected, shelfCalculationIsPresent { return 0 }
        guard let selection = model.appSelection else { return nil }
        return selection + (shelfCalculationIsPresent ? 1 : 0)
    }

    private func setShelfPosition(_ position: Int?) {
        guard let position else {
            model.calculationSelected = false
            model.appSelection = nil
            return
        }
        if shelfCalculationIsPresent, position == 0 {
            model.calculationSelected = true
            model.appSelection = nil
            return
        }
        model.calculationSelected = false
        let offset = shelfCalculationIsPresent ? 1 : 0
        model.appSelection = max(0, position - offset)
    }

    private func move(_ delta: Int) {
        if model.mode == .search, shelfPosition != nil {
            let count = shelfItemCount
            guard count > 0 else {
                setShelfPosition(nil)
                return
            }
            let current = shelfPosition ?? 0
            setShelfPosition((current + delta + count) % count)
            MiniMapController.shared.hide()
            return
        }
        let count = model.filtered.count
        guard count > 0 else {
            if model.isLoadingWindows { pendingBrowseSteps += delta }
            return
        }
        model.selection = (model.selection + delta + count) % count
        suppressReleaseActivation = false
        // The keyboard owns the selection from now on: a pointer standing still
        // over a card is not a reason to take it back (T28).
        hoverAnchor = NSEvent.mouseLocation
        highlightSelection()
    }

    /// Arrow keys in search mode walk the applications shelf and the window
    /// grid as one column: the shelf sits just under the field, so Up from the
    /// first window row enters it and Down from it returns to the windows.
    private func moveGrid(_ dx: Int, _ dy: Int) {
        if model.mode == .search {
            moveSearchGrid(dx, dy)
            return
        }
        let count = model.filtered.count
        guard count > 0 else { return }
        let columns = max(1, model.columns)
        var index = model.selection + dx + dy * columns
        if index < 0 { index = 0 }
        if index >= count { index = count - 1 }
        model.selection = index
        suppressReleaseActivation = false
        hoverAnchor = NSEvent.mouseLocation
        highlightSelection()
    }

    private func moveSearchGrid(_ dx: Int, _ dy: Int) {
        let shelfCount = shelfItemCount
        if let position = shelfPosition {
            if dx != 0, shelfCount > 0 {
                setShelfPosition(min(max(position + dx, 0), shelfCount - 1))
                hoverAnchor = NSEvent.mouseLocation
                MiniMapController.shared.hide()
            } else if dy > 0, !model.filtered.isEmpty {
                setShelfPosition(nil)
                model.selection = min(model.selection, model.filtered.count - 1)
                hoverAnchor = NSEvent.mouseLocation
                highlightSelection()
            }
            return
        }

        let count = model.filtered.count
        let columns = max(1, model.columns)
        guard count > 0 else {
            if shelfCount > 0 {
                // The calculation chip, when present, is the first item: with
                // no windows a Down reaches it, and Return copies the result.
                setShelfPosition(0)
                MiniMapController.shared.hide()
            }
            return
        }

        // The shelf is above the grid: Up from the first row enters it, and the
        // selection keeps its column when it comes back.
        if dy < 0, model.selection < columns, shelfCount > 0 {
            setShelfPosition(0)
            hoverAnchor = NSEvent.mouseLocation
            MiniMapController.shared.hide()
            return
        }

        var index = model.selection + dx + dy * columns
        if index < 0 { index = 0 }
        if index >= count { index = count - 1 }
        model.selection = index
        hoverAnchor = NSEvent.mouseLocation
        highlightSelection()
    }

    /// The pointer asks for the card under it — but only when it is actually
    /// being moved. While the arrow keys scroll the grid under a still cursor,
    /// SwiftUI reports the card that ends up beneath it as hovered; accepting
    /// that would snatch the selection back from the keyboard every time. A
    /// report from the same place as the last one is not a move, so it is
    /// ignored, and the card the keyboard chose stays chosen (T28).
    private func pointerHovered(_ index: Int) {
        let now = NSEvent.mouseLocation
        let moved = Self.pointerMoved(from: hoverAnchor, to: now)
        hoverAnchor = now
        guard moved, index != model.selection || model.appSelection != nil
                || model.calculationSelected else { return }
        setShelfPosition(nil)
        model.selection = index
        highlightSelection()
    }

    /// The pointer asks for the calculation chip, under the same real-movement
    /// rule as the cards (U1).
    private func pointerHoveredCalculation() {
        let now = NSEvent.mouseLocation
        let moved = Self.pointerMoved(from: hoverAnchor, to: now)
        hoverAnchor = now
        guard moved, model.calculationSelected == false else { return }
        setShelfPosition(0)
        MiniMapController.shared.hide()
    }

    /// The pointer asks for an application chip, under the same real-movement
    /// rule as the cards so the keyboard is not overridden by a still cursor.
    private func pointerHoveredApplication(_ index: Int) {
        let now = NSEvent.mouseLocation
        let moved = Self.pointerMoved(from: hoverAnchor, to: now)
        hoverAnchor = now
        guard moved, index != model.appSelection || model.calculationSelected else { return }
        model.calculationSelected = false
        model.appSelection = index
        MiniMapController.shared.hide()
    }

    /// Whether a pointer report is a real move: a point of jitter is not one.
    /// Pure, so the rule can be tested without a mouse (T28).
    static func pointerMoved(from anchor: CGPoint, to point: CGPoint) -> Bool {
        abs(point.x - anchor.x) > 1 || abs(point.y - anchor.y) > 1
    }

    /// Shows the whole layout on the overlay with the selection highlighted, so
    /// the user keeps the context of where each window sits (A15).
    private func highlightSelection() {
        guard WorkspaceStore.shared.showMiniMap else { return }
        guard model.appSelection == nil else {
            MiniMapController.shared.hide()
            return
        }
        let list = model.filtered
        guard model.selection < list.count else { return }
        let selected = list[model.selection]
        let mapped = model.items.map { window in
            WorkspaceWindow(title: window.title, appName: window.appName,
                            x: window.frame.minX, y: window.frame.minY,
                            width: window.frame.width, height: window.frame.height,
                            systemID: window.id)
        }
        let highlighted = Set(mapped.filter { $0.systemID == selected.id }.map(\.id))
        MiniMapController.shared.show(windows: mapped, highlightedIDs: highlighted)
    }

    /// The modifiers to hold while cycling: those of the binding in force,
    /// without ⇧, which only picks the direction. ⌥ when the row is off.
    static func holdModifiers(for bindings: ShortcutBindings, backwards: Bool) -> Int {
        let id = backwards ? "panel.switcherBack" : "panel.switcher"
        let held = (bindings.binding(for: id)?.modifiers ?? 0) & (controlKey | optionKey | cmdKey)
        return held == 0 ? optionKey : held
    }

    static func releasesSwitcher(_ flags: NSEvent.ModifierFlags, holding modifiers: Int) -> Bool {
        ShortcutBinding.carbonModifiers(from: flags) & modifiers == 0
    }

    private func installMonitor() {
        removeMonitor()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self else { return event }
            return self.handle(event) ? nil : event
        }
    }

    private func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
    }

    private func handle(_ event: NSEvent) -> Bool {
        if event.type == .flagsChanged {
            if model.mode == .browse,
               Self.releasesSwitcher(event.modifierFlags, holding: holdModifiers) {
                if suppressReleaseActivation {
                    suppressReleaseActivation = false
                    return true
                }
                if model.isLoadingWindows {
                    if model.items.isEmpty {
                        pendingReleaseActivation = true
                    } else {
                        activateSelection()
                    }
                } else {
                    activateSelection()
                }
                return true
            }
            return false
        }
        switch event.keyCode {
        case 53:                                           // Esc: leave the group, then close
            // While browsing Esc first leaves the group being edited; while
            // searching it closes the palette, as it always did.
            if model.mode == .browse, model.selectedGroupSlot != nil {
                deselectGroup()
            } else {
                hide()
            }
            return true
        case 36, 76:                                       // Return / Enter
            // A selected group means "lay it out" while browsing; while
            // searching ↩ opens the highlighted result and ⌘↩ still recalls the
            // group being edited. On an application row ⌘↩ asks for a new
            // instance, which is what the retired launcher used to do (R12).
            if let slot = model.selectedGroupSlot,
               model.mode == .browse || event.modifierFlags.contains(.command) {
                recallGroupFromColumn(slot)
            } else {
                activateSelection(newInstance: event.modifierFlags.contains(.command))
            }
            return true
        case 51:                                           // Delete: reset the selected group
            guard model.mode == .browse, let slot = model.selectedGroupSlot else { return false }
            requestGroupReset(slot)
            return true
        case 123: moveGrid(-1, 0); return true             // Left
        case 124: moveGrid(1, 0); return true              // Right
        case 125: moveGrid(0, 1); return true              // Down
        case 126: moveGrid(0, -1); return true             // Up
        case 48: return true                               // Tab: cycling is the global ⌥⇥ hot key
        case 49:                                           // Space: the search field
            guard model.mode == .browse else { return false }
            enterSearch()
            return true
        default: break
        }
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let digit = Self.groupSlot(for: event, characters: key)
        // ⌘1…⌘9 picks a group from the column. The column shows in both modes,
        // and the keys are only meaningful with ⌘, so this works while
        // searching too (it never steals a letter typed into the field).
        if event.modifierFlags.contains(.command), let digit {
            selectGroup(digit)
            return true
        }
        // The rest are matched by the character the key produces (so they follow
        // the active keyboard layout) and only in browse mode, where Option is
        // held; in search mode they belong to the filter field.
        guard model.mode == .browse else { return false }
        // ⌥1…⌥9 adds or removes the card under the highlight to/from that group:
        // the practical way to build a group, moving with Tab / the arrows.
        if let digit, let window = selectedWindow() {
            toggleGroupMember(window.id, slot: digit)
            return true
        }
        // ⌥K keeps the highlighted window sharp under the focus dim (T62):
        // the keyboard counterpart of ⌥-clicking a card.
        if (key == "k" || (key.isEmpty && event.keyCode == 40)),
           let window = selectedWindow() {
            suppressReleaseActivation = true
            toggleVeilWindow(window.id)
            return true
        }
        let isQ = key == "q" || (key.isEmpty && event.keyCode == 12)
        let isM = key == "m" || (key.isEmpty && event.keyCode == 46)
        guard isQ || isM else { return false }
        suppressReleaseActivation = true
        if isM {
            minimizeSelection()                            // ⌥M — minimise
        } else if event.modifierFlags.contains(.shift) {
            quitSelection()                                // ⌥⇧Q — quit app
        } else {
            closeSelection()                               // ⌥Q — close window
        }
        return true
    }

    private func selectedWindow() -> ActionableWindow? {
        let list = model.filtered
        guard model.selection < list.count else { return nil }
        return list[model.selection]
    }

    /// The group number (1…9) behind a key press, or nil. Read from the character
    /// the key produces, falling back to the physical number row because ⌥ turns
    /// digits into symbols on most layouts (⌥1 → “¡”).
    private static func groupSlot(for event: NSEvent, characters: String) -> Int? {
        if let slot = Int(characters), (1...9).contains(slot) { return slot }
        let row: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
        guard let index = row.firstIndex(of: event.keyCode) else { return nil }
        return index + 1
    }

    // MARK: - Ticked cards and the layout commands

    /// Drops ids that no longer exist (after a close/quit or a re-scan).
    private func pruneSelection() {
        guard !model.selectedIDs.isEmpty else { return }
        let live = Set(model.items.map(\.id))
        model.selectedIDs.formIntersection(live)
    }

    /// Applies a layout command to the ticked windows — the members of the group
    /// being edited — or to all of them when no group is selected (nothing is
    /// ticked then). The palette closes and the ticks are cleared.
    private func applyLayout(_ command: PaletteLayoutCommand) {
        guard let store else { return }
        let selected = model.items.filter { model.selectedIDs.contains($0.id) }
        store.lastLayoutSelection = selected
        model.selectedIDs = []
        hide()
        switch command {
        case .tile:
            store.tileOnScreen(gap: store.gap, selection: selected)
        case .goldenSpiral:
            store.autoLayout(selection: selected)
        case .auto:
            store.suggestLayout(selection: selected)
        case .content:
            store.contentLayout(selection: selected)
        case .focus:
            store.focus(on: selected)
        }
    }

    // MARK: - Groups in the side column (G3)

    /// Rebuilds the nine rows from the store. Cheap (no window scan), so it runs
    /// on every refresh to keep the counts live.
    private func refreshGroupRows() {
        guard let store else { return }
        model.groupRows = (1...9).map { slot in
            let group = store.groups[slot]
            return PaletteGroupRow(slot: slot, name: group?.name, memberCount: group?.members.count ?? 0,
                                   isOnScreen: store.activeGroupSlot == slot)
        }
    }

    /// Aligns the ticks with the selected group, so the ticks *are* the group:
    /// one system, which is also what the column's count and the card badges
    /// are read from.
    private func syncGroupTicks() {
        guard let store, let slot = model.selectedGroupSlot else { return }
        model.selectedIDs = Set(store.groupMembers(of: slot, among: model.items).map(\.id))
    }

    /// Selects group `slot` for editing, or deselects it when it is already the
    /// selected one. Selecting sets the ticks to its members; the ticks exist
    /// only for the group being edited.
    private func selectGroup(_ slot: Int) {
        guard (1...9).contains(slot) else { return }
        if model.selectedGroupSlot == slot {
            deselectGroup()
            return
        }
        model.selectedGroupSlot = slot
        model.groupPendingReset = nil
        // Editing a group is about windows: leave the applications shelf before
        // the ticks are shown, so Return recalls instead of launching an app.
        model.appSelection = nil
        refreshGroupRows()
        syncGroupTicks()
    }

    /// Leaves group editing. The ticks belong to the group, so they go with it.
    private func deselectGroup() {
        guard model.selectedGroupSlot != nil else { return }
        model.selectedGroupSlot = nil
        model.groupPendingReset = nil
        model.selectedIDs = []
    }

    /// Adds or removes the window behind card `id` to/from group `slot`, and
    /// persists it. The store shows the HUD. The group is not selected in the
    /// column: ⌥1…⌥9 edits membership while you keep browsing.
    private func toggleGroupMember(_ id: String, slot: Int) {
        guard let store, let window = model.items.first(where: { $0.id == id }) else { return }
        store.toggleMembership(of: window, in: slot)
        refreshGroupState()
    }

    /// Adds or removes the card from the focus dim's keep-sharp set (T62). The
    /// palette stays open: the point is picking several windows in one visit,
    /// and the veil behind the palette follows each pick.
    private func toggleVeilWindow(_ id: String) {
        guard let store, let window = model.items.first(where: { $0.id == id }) else { return }
        store.toggleVeilSelection(window)
        syncVeilSelection()
    }

    /// Adds or removes the card from the group currently being edited.
    private func toggleGroupMember(_ id: String) {
        guard let slot = model.selectedGroupSlot else { return }
        toggleGroupMember(id, slot: slot)
    }

    /// Recalls a group and closes the palette, like pressing its global
    /// shortcut but with the palette's own list of windows.
    private func recallGroupFromColumn(_ slot: Int) {
        guard let store else { return }
        hide()
        store.recallGroup(slot: slot)
    }

    /// Reset is destructive but trivially undone (members are re-added), so the
    /// confirmation lives in the row: the first press arms it, the second
    /// clears. No modal inside a non-activating panel.
    private func requestGroupReset(_ slot: Int) {
        guard let store else { return }
        if model.groupPendingReset == slot {
            model.groupPendingReset = nil
            store.clearGroup(slot: slot)
            refreshGroupState()
        } else {
            model.groupPendingReset = slot
        }
    }

    /// Keeps the column and the badges live: the counts and the group numbers on
    /// the cards follow changes made anywhere (global shortcuts, the menu, this
    /// column), and while a group is being edited the ticks follow too.
    private func refreshGroupState() {
        refreshGroupRows()
        refreshGroupBadges()
        syncVeilSelection()
        guard model.selectedGroupSlot != nil else { return }
        syncGroupTicks()
    }

    /// Keeps the eye badges aligned with the veil's set, which also loses a
    /// window when it closes.
    private func syncVeilSelection() {
        guard let store else { return }
        model.veilIDs = Set(store.veilSelection.map(\.id))
    }

    /// Recomputes which groups each visible card belongs to, for the badges on
    /// the thumbnails.
    private func refreshGroupBadges() {
        guard let store, model.showsGroups else {
            model.groupBadges = [:]
            return
        }
        model.groupBadges = store.groupSlots(among: model.items)
    }

    // MARK: - Applications shelf

    /// Starts (or joins) the application scan. The first search of a session
    /// pays for it; later searches reuse the inventory for a couple of minutes.
    private func loadApplications() {
        // Read here, never polled: the shelf's order changes only when an
        // application is opened (R12).
        model.applicationUsage = ApplicationUsageStore.shared.usage
        if model.applications.isEmpty { model.isLoadingApplications = true }
        ApplicationCatalog.shared.loadIfNeeded { [weak self] applications in
            guard let self else { return }
            self.model.applications = applications
            self.model.isLoadingApplications = false
            guard self.isVisible, self.model.mode == .search else { return }
            self.reconcileApplicationSelection()
        }
        // A cached catalog answers synchronously and already cleared the flag.
        if model.applications.isEmpty, !ApplicationCatalog.shared.applications.isEmpty {
            model.applications = ApplicationCatalog.shared.applications
            model.isLoadingApplications = false
            reconcileApplicationSelection()
        } else if model.applications.isEmpty {
            model.isLoadingApplications = ApplicationCatalog.shared.isLoading
        }
    }

    /// Keeps the highlighted shelf row valid after a query or window change, and
    /// hands the selection to the first application when no window matches.
    private func reconcileApplicationSelection() {
        guard model.mode == .search else {
            model.appSelection = nil
            model.calculationSelected = false
            return
        }
        if model.calculation == nil { model.calculationSelected = false }
        let applications = model.matchingApplications
        if applications.isEmpty {
            model.appSelection = nil
            return
        }
        if let selection = model.appSelection {
            model.appSelection = min(max(0, selection), applications.count - 1)
        } else if model.filtered.isEmpty, model.calculationSelected == false {
            model.appSelection = 0
        }
    }

    /// One icon at a time, when the shelf is about to draw the chip. Loading
    /// every match here would put Launch Services work on the typing path; the
    /// lazy HStack asks only for the chips that are actually on screen. The
    /// small cache is bounded and cleared when the palette closes.
    private func loadApplicationIcon(_ id: String) {
        guard model.applicationIcons[id] == nil,
              let application = model.applications.first(where: { $0.id == id }) else { return }
        model.applicationIcons[id] = NSWorkspace.shared.icon(forFile: application.path)
        if model.applicationIcons.count > 32 {
            let keep = Set(model.matchingApplications.map(\.id))
            model.applicationIcons = model.applicationIcons.filter { keep.contains($0.key) }
        }
    }

    /// The field changed: re-rank the applications and keep one selection
    /// meaningful. Windows stay the primary choice unless none matches, and a
    /// query that is an expression starts on its result (U1).
    private func queryChanged() {
        model.selection = 0
        updateCalculation()
        reconcileApplicationSelection()
        if model.appSelection == nil, model.calculationSelected == false {
            highlightSelection()
        } else {
            MiniMapController.shared.hide()
        }
    }

    /// Parses the field once per change, not per frame. The chip takes the
    /// selection only when nothing else can: an empty window list and no
    /// application match, which is exactly the "type 12*3, press Return" case.
    private func updateCalculation() {
        let calculation = model.mode == .search ? PaletteMath.evaluate(model.query) : nil
        model.calculation = calculation
        guard calculation != nil else {
            model.calculationSelected = false
            return
        }
        if model.filtered.isEmpty, model.matchingApplications.isEmpty {
            model.calculationSelected = true
            model.appSelection = nil
        }
    }

    private func launchApplication(_ id: String, newInstance: Bool = false) {
        guard let application = model.matchingApplications.first(where: { $0.id == id }) else { return }
        hide()
        ApplicationCatalog.shared.launch(application, newInstance: newInstance) { [weak self] error in
            if let error {
                HUDController.shared.show(
                    HUDMessage.applicationCouldNotOpen(name: application.name))
                MakiLog.palette.error("application launch failed: \(error.localizedDescription, privacy: .private)")
            } else {
                // The shelf opens on the applications opened most recently, so
                // an opening is what keeps it current (R12).
                ApplicationUsageStore.shared.record(application)
                self?.model.applicationUsage = ApplicationUsageStore.shared.usage
                WorkspaceStore.shared.status = "\(application.name) · launched"
            }
        }
    }

    /// Re-fits the panel after the window list shrank, so the grid and the
    /// panel keep matching the number of cards.
    private func refreshLayout() {
        guard let store, let panel, isVisible else { return }
        updateLayout(in: panel, store: store, rescan: false)
    }

    /// ⌥Q: closes the highlighted window (the app keeps its unsaved-changes
    /// prompt). The card is removed in place so the grid does not shuffle, then
    /// the list is reconciled once the window is really gone.
    private func closeSelection() {
        guard let window = selectedWindow() else { return }
        suppressReleaseActivation = true
        WorkspaceStore.shared.close(window)
        model.items.removeAll { $0.id == window.id }
        model.previews[window.id] = nil
        pruneSelection()
        refreshGroupState()
        guard !model.items.isEmpty else { hide(); return }
        model.selection = min(model.selection, max(0, model.filtered.count - 1))
        loadPreviews(for: model.items, refresh: false)
        highlightSelection()
        refreshLayout()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, self.isVisible else { return }
            self.reconcileItems()
        }
    }

    /// ⌥M: minimises the highlighted window. It is updated in place (staying in
    /// the grid with a Dock icon, so it can be brought back) to keep the order
    /// and the selection stable.
    private func minimizeSelection() {
        guard let window = selectedWindow() else { return }
        suppressReleaseActivation = true
        WorkspaceStore.shared.minimize(window)
        if let index = model.items.firstIndex(where: { $0.id == window.id }) {
            model.items[index].minimized = true
            model.items[index].state = .minimized
        }
        model.previews[window.id] = nil
        highlightSelection()
    }

    /// ⌥⇧Q: quits the selected window's application (`terminate()`, never forced,
    /// so the app keeps its save prompts). All that app's cards are removed.
    private func quitSelection() {
        guard let window = selectedWindow() else { return }
        suppressReleaseActivation = true
        WorkspaceStore.shared.quit(window)
        let pid = window.pid
        model.items.removeAll { $0.pid == pid }
        model.previews = model.previews.filter { key, _ in
            model.items.contains { $0.id == key && !$0.minimized }
        }
        pruneSelection()
        refreshGroupState()
        guard !model.items.isEmpty else { hide(); return }
        model.selection = min(model.selection, max(0, model.filtered.count - 1))
        loadPreviews(for: model.items, refresh: false)
        highlightSelection()
        refreshLayout()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.isVisible else { return }
            self.reconcileItems()
        }
    }

    /// Re-reads the list after a close, in case the app kept the window open
    /// (unsaved-changes prompt) or other windows changed meanwhile.
    private func reconcileItems() {
        WindowIndex.shared.invalidate()
        let generation = loadGeneration
        WindowIndex.shared.refreshAsync { [weak self] _ in
            guard let self, self.isVisible, self.loadGeneration == generation else { return }
            self.applyReconciledItems()
        }
    }

    private func applyReconciledItems() {
        let store = WorkspaceStore.shared
        let fresh = orderedForSession(store.orderedWindowsForPalette(store.cachedActionableWindows()))
        guard !fresh.isEmpty || model.mode == .search else { hide(); return }
        let selectedID = selectedWindow()?.id
        model.items = fresh
        pruneSelection()
        refreshGroupState()
        model.previews = model.previews.filter { key, _ in
            fresh.contains { $0.id == key && !$0.minimized }
        }
        if let selectedID, let index = model.filtered.firstIndex(where: { $0.id == selectedID }) {
            model.selection = index
        } else {
            model.selection = min(model.selection, max(0, model.filtered.count - 1))
        }
        reconcileApplicationSelection()
        loadPreviews(for: model.items, refresh: false)
        highlightSelection()
        refreshLayout()
    }

    private func activateSelection(newInstance: Bool = false) {
        if model.mode == .search, model.calculationSelected,
           let calculation = model.calculation {
            copyCalculation(calculation)
            return
        }
        if model.mode == .search, let selection = model.appSelection,
           selection < model.matchingApplications.count {
            launchApplication(model.matchingApplications[selection].id, newInstance: newInstance)
            return
        }
        let list = model.filtered
        guard model.selection < list.count else { hide(); return }
        activate(list[model.selection].id)
    }

    /// Copies the result of the selected calculation chip, if any (U1).
    private func copySelectedCalculation() {
        guard model.calculationSelected, let calculation = model.calculation else { return }
        copyCalculation(calculation)
    }

    /// Copies the result, records it in the in-memory history and closes the
    /// palette; the HUD says what went to the clipboard (U1).
    private func copyCalculation(_ calculation: PaletteCalculation) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard pasteboard.setString(calculation.text, forType: .string) else {
            HUDController.shared.show(HUDMessage.clipboardWriteFailed)
            return
        }
        ClipboardHistory.shared.insert(calculation.text)
        ClipboardHistory.shared.markPasteboardSeen()
        HUDController.shared.show(HUDMessage.calculationCopied(calculation.text))
        hide()
    }

    private func orderedForSession(_ incoming: [ActionableWindow]) -> [ActionableWindow] {
        let byID = Dictionary(incoming.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
        return PaletteOrdering.stableOrder(existing: model.items.map(\.id), incoming: incoming.map(\.id))
            .compactMap { byID[$0] }
    }

    private func initialBrowseSelection() -> Int {
        let ids = model.filtered.map(\.id)
        guard !ids.isEmpty else { return 0 }
        let initial = PaletteOrdering.initialSelection(ids: ids, origin: originWindowID, backwards: openedBackwards)
        return ((initial + pendingBrowseSteps) % ids.count + ids.count) % ids.count
    }

    /// Acts on the window already in `model.items` — no second full desktop scan,
    /// and the action is never lost if an id changed meanwhile (A11). Brings an
    /// off-screen window back on screen, not just to the front.
    private func activate(_ id: String) {
        guard let window = model.items.first(where: { $0.id == id }) else { hide(); return }
        hide(afterChoosing: window)
        WorkspaceStore.shared.bringOnScreen(window)
    }

    /// Places the panel: full screen fills the visible frame exactly, compact is
    /// centred but shifted away from the overlay so they don't overlap.
    private func place(_ panel: NSWindow, store: WorkspaceStore, layout: PaletteLayout, screen: NSScreen?) {
        guard let screen else { return }
        let frame = screen.visibleFrame
        switch layout {
        case .fullScreen:
            panel.setFrame(CGRect(origin: frame.origin, size: panel.frame.size), display: true)
            return
        case .compact:
            let origin = Self.compactOrigin(screen: frame, size: panel.frame.size)
            panel.setFrameOrigin(origin)
        }
    }

    /// Where a compact palette goes on its screen: centred on the screen's
    /// visible frame. Pure, so it can be tested.
    static func compactOrigin(screen frame: CGRect, size: CGSize) -> CGPoint {
        CGPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2)
    }

    private func selectPresentationScreen(_ location: PaletteScreenLocation) {
        presentationDisplayID = location.targetScreen().flatMap(Self.displayID)
    }

    private var presentationScreen: NSScreen? {
        let screens = NSScreen.screens
        if let presentationDisplayID,
           let screen = screens.first(where: { Self.displayID($0) == presentationDisplayID }) {
            return screen
        }
        // The opening display may have been disconnected while the panel is up.
        return NSScreen.main ?? screens.first
    }

    private static func displayID(_ screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private func makePanel(size: CGSize) -> PalettePanel {
        let panel = PalettePanel(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        return panel
    }
}

final class PalettePanel: FloatingPanel {
    override class var style: Style { .utility }
}

struct PaletteView: View {
    @Bindable var model: PaletteModel
    let onActivate: (String) -> Void
    let onClose: () -> Void
    let onLayoutCommand: (PaletteLayoutCommand) -> Void
    /// The field took the focus: behave as a search from now on.
    let onFocusSearch: () -> Void
    /// Groups column (G3).
    let onSelectGroup: (Int) -> Void
    let onRecallGroup: (Int) -> Void
    let onResetGroup: (Int) -> Void
    let onToggleGroupMember: (String) -> Void
    /// Adds or removes the window from the focus dim's keep-sharp set (T62).
    let onToggleVeilWindow: (String) -> Void
    /// The pointer moved over a card (T28).
    let onHoverCard: (Int) -> Void
    /// The pointer moved over an application in the search shelf.
    let onHoverApplication: (Int) -> Void
    /// Copies the calculation result under the field (U1).
    let onActivateCalculation: () -> Void
    /// The pointer moved over the calculation chip.
    let onHoverCalculation: () -> Void
    /// Launch the application with this bundle path.
    let onLaunchApplication: (String) -> Void
    /// Load the icon for an application chip when it first scrolls into view.
    let onApplicationIconNeeded: (String) -> Void
    /// Search filtering can change the selected row without changing its index.
    let onQueryChange: () -> Void
    let onCardVisibility: (String, Bool) -> Void

    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 0) {
            // The groups column can be hidden in Settings ▸ Panels (T55). Off
            // means no column and no divider: the panel is as wide as its cards,
            // and the group keys and badges go with it.
            if model.showsGroups {
                groupsColumn
                Rectangle()
                    .fill(model.theme.border.opacity(0.5))
                    .frame(width: 1)
            }
            VStack(spacing: 0) {
                // One panel, one set of elements: the field is always here. The
                // mode only decides who owns the keyboard — browsing keeps it
                // unfocused and dimmed (⌥ is held, releasing picks a window),
                // searching focuses it and keeps the panel open.
                HStack {
                    Spacer()
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass").foregroundStyle(model.theme.subtext)
                        TextField(model.mode == .search ? "Filter windows and applications…" : "Filter windows — ⌥Space",
                                  text: $model.query)
                            .textFieldStyle(.plain)
                            .font(.system(size: 18 * scale))
                            .foregroundStyle(model.theme.text)
                            .frame(width: 320 * scale)
                            .focused($focused)
                            .onSubmit { activateSelection() }
                            // In browse mode the keyboard belongs to the grid,
                            // and a field that cannot take the focus is
                            // the only way to keep it out when the panel
                            // becomes key: otherwise AppKit hands the focus to
                            // the first thing that will take it — this field —
                            // and ⌥Tab starts typing into a search (T29).
                            // A click still turns the palette into a search,
                            // through the container's tap below.
                            .disabled(model.mode != .search)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if model.mode != .search { onFocusSearch() }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: MakiRadius.card, style: .continuous)
                            .fill(model.theme.surface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: MakiRadius.card, style: .continuous)
                            .strokeBorder(
                                model.mode == .search
                                    ? model.theme.accent.opacity(0.55)
                                    : model.theme.border.opacity(0.5),
                                lineWidth: 1)
                    )
                    .opacity(model.mode == .search ? 1 : 0.7)
                    Spacer()
                }
                .padding(.vertical, 14)
                // A toolbar hairline: the field is chrome, the grid below is
                // content, and the two should not read as one block.
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(model.theme.border.opacity(0.35))
                        .frame(height: 1)
                }

                if model.mode == .search {
                    applicationShelf
                }

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(model.metrics.cardWidth), spacing: model.metrics.spacing),
                                                 count: model.columns),
                                  spacing: model.metrics.spacing) {
                            ForEach(Array(model.filtered.enumerated()), id: \.element.id) { index, window in
                                PaletteCard(window: window,
                                            preview: model.previews[window.id],
                                            showPreview: model.showPreview,
                                            tinted: model.tintedCards,
                                            selected: model.appSelection == nil && index == model.selection,
                                            layoutSelected: model.selectedIDs.contains(window.id),
                                            keptSharp: model.veilIDs.contains(window.id),
                                            metrics: model.metrics,
                                            theme: model.theme,
                                            groupSlots: PaletteGroupVisibility.badges(
                                                model.groupBadges[window.id] ?? [],
                                                showsGroups: model.showsGroups),
                                            editedSlot: model.selectedGroupSlot)
                                    .id(window.id)
                                    .onAppear { onCardVisibility(window.id, true) }
                                    .onDisappear { onCardVisibility(window.id, false) }
                                    // The pointer chooses a card only when it is
                                    // actually moving: entering it, or moving
                                    // inside it (continuous hover is what makes
                                    // the second case work). A report with the
                                    // pointer still where the keyboard left it is
                                    // ignored by the palette (T28).
                                    .onHover { if $0 { onHoverCard(index) } }
                                    .onContinuousHover { phase in
                                        if case .active = phase { onHoverCard(index) }
                                    }
                                    .onTapGesture { chooseCard(window) }
                                    .accessibilityAddTraits(.isButton)
                                    .accessibilityAction { chooseCard(window) }
                            }
                        }
                        // Fixed-width cards keep every preview box at the screen's
                        // proportions; the grid is then centred in the panel.
                        .frame(width: model.metrics.gridWidth)
                        .padding(model.metrics.padding)
                        // Full screen fills the screen: centre the grid vertically
                        // when it is shorter than the space, so few windows are not
                        // stuck to the top. Compact keeps the panel snug to the grid.
                        .frame(maxWidth: .infinity,
                               minHeight: model.metrics.layout == .fullScreen ? model.metrics.gridAreaHeight : 0,
                               alignment: .center)
                    }
                    .overlay {
                        if model.filtered.isEmpty && model.isLoadingWindows {
                            VStack(spacing: 10) {
                                ProgressView().controlSize(.small)
                                Text("Finding windows…")
                                    .font(.system(size: model.metrics.fontSize))
                                    .foregroundStyle(model.theme.subtext)
                            }
                        } else if model.mode == .search, !model.query.isEmpty,
                                  model.filtered.isEmpty,
                                  model.matchingApplications.isEmpty,
                                  !model.isLoadingApplications {
                            Text("No windows or applications match")
                                .font(.system(size: model.metrics.fontSize))
                                .foregroundStyle(model.theme.subtext)
                        } else if model.mode == .search, !model.query.isEmpty,
                                  model.filtered.isEmpty,
                                  !model.matchingApplications.isEmpty {
                            Text("No matching windows")
                                .font(.system(size: model.metrics.fontSize))
                                .foregroundStyle(model.theme.subtext)
                        }
                    }
                    .onChange(of: model.selection) { _, _ in
                        let list = model.filtered
                        if model.selection < list.count {
                            if model.animationsEnabled {
                                withAnimation(.easeOut(duration: model.animationDuration)) {
                                    proxy.scrollTo(list[model.selection].id, anchor: .center)
                                }
                            } else {
                                proxy.scrollTo(list[model.selection].id, anchor: .center)
                            }
                        }
                    }
                }
            }
            Rectangle()
                .fill(model.theme.border.opacity(0.5))
                .frame(width: 1)
            actionsColumn
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: model.metrics.panelCornerRadius)
            .fill(model.theme.background.opacity(model.opacity)))
        // The side columns now paint their own tone: clip the content so
        // their square corners cannot cover the panel's rounded ones.
        .clipShape(RoundedRectangle(cornerRadius: model.metrics.panelCornerRadius,
                                    style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: model.metrics.panelCornerRadius)
            .stroke(model.theme.border, lineWidth: 1))
        .onChange(of: model.query) { _, _ in
            model.selection = 0
            onQueryChange()
        }
        .onChange(of: model.mode) { _, mode in
            focused = mode == .search
            if mode != .search { focused = false }
        }
        .onChange(of: model.focusToken) { _, _ in
            if model.mode == .search { focused = true }
        }
        // Whatever puts the caret in the field — ⌥Space, or a click — turns the
        // palette into a search: from then on it stays open when ⌥ is released
        // and the keys go to the field.
        .onChange(of: focused) { _, isFocused in
            if isFocused, model.mode == .browse { onFocusSearch() }
        }
        .onAppear { focused = model.mode == .search }
    }

    private var scale: CGFloat { model.metrics.fontSize / 12 }

    // MARK: - Applications shelf

    /// Installed applications matching the shared query, in the space between
    /// the field and the window grid. It is reserved in search mode so the panel
    /// does not jump while the results change; browse mode has no shelf.
    private var applicationShelf: some View {
        let applications = model.matchingApplications
        let onlyCalculation = model.calculation != nil && applications.isEmpty
        return VStack(alignment: .leading, spacing: 6 * scale) {
            HStack(spacing: 6) {
                Image(systemName: onlyCalculation ? "equal.circle" : "square.grid.2x2")
                    .font(.system(size: 10 * scale))
                Text(onlyCalculation ? "CALCULATION" : "APPLICATIONS")
                    .font(.system(size: 10 * scale, weight: .bold))
                    .tracking(0.6)
                if !applications.isEmpty {
                    Text("\(applications.count)")
                        .font(.system(size: 10 * scale, weight: .semibold).monospacedDigit())
                        .foregroundStyle(model.theme.subtext.opacity(0.8))
                }
                Spacer()
                if model.calculationSelected {
                    Text("⏎ copy")
                        .font(.system(size: 9.5 * scale, weight: .semibold).monospaced())
                } else if model.isLoadingApplications && model.calculation == nil {
                    ProgressView().controlSize(.mini)
                } else if model.appSelection != nil {
                    Text("⏎ launch · ⌘⏎ new")
                        .font(.system(size: 9.5 * scale, weight: .semibold).monospaced())
                }
            }
            .foregroundStyle(model.theme.subtext)
            .padding(.horizontal, model.metrics.padding)

            if applications.isEmpty, model.calculation == nil {
                Text(emptyApplicationMessage)
                    .font(.system(size: 11 * scale))
                    .foregroundStyle(model.theme.subtext)
                    .padding(.horizontal, model.metrics.padding)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 8 * scale) {
                            if let calculation = model.calculation {
                                Button {
                                    onActivateCalculation()
                                } label: {
                                    calculationTile(calculation, selected: model.calculationSelected)
                                }
                                .buttonStyle(.plain)
                                .id(Self.calculationChipID)
                                .onHover { inside in
                                    if inside { onHoverCalculation() }
                                }
                                .onContinuousHover { phase in
                                    if case .active = phase { onHoverCalculation() }
                                }
                            }
                            ForEach(Array(applications.enumerated()), id: \.element.id) { index, application in
                                Button {
                                    onLaunchApplication(application.id)
                                } label: {
                                    applicationTile(application, selected: model.appSelection == index)
                                }
                                .buttonStyle(.plain)
                                .id(application.id)
                                .onAppear { onApplicationIconNeeded(application.id) }
                                .onHover { inside in
                                    if inside { onHoverApplication(index) }
                                }
                                .onContinuousHover { phase in
                                    if case .active = phase { onHoverApplication(index) }
                                }
                            }
                        }
                        .padding(.horizontal, model.metrics.padding)
                        .padding(.vertical, 2)
                    }
                    .onChange(of: model.appSelection) { _, selection in
                        guard let selection, selection < applications.count else { return }
                        proxy.scrollTo(applications[selection].id, anchor: .center)
                    }
                    .onChange(of: model.calculationSelected) { _, selected in
                        guard selected else { return }
                        proxy.scrollTo(Self.calculationChipID, anchor: .leading)
                    }
                }
            }
        }
        .padding(.bottom, 6 * scale)
        .frame(height: PaletteLayoutEngine.applicationShelfHeight(for: model.metrics.layout),
               alignment: .top)
        .clipped()
    }

    private static let calculationChipID = "palette.calculation"

    private func calculationTile(_ calculation: PaletteCalculation,
                                 selected: Bool) -> some View {
        HStack(spacing: 8 * scale) {
            Image(systemName: "equal.circle")
                .font(.system(size: 22 * scale))
                .frame(width: 28 * scale, height: 28 * scale)
                .foregroundStyle(selected ? model.theme.accent : model.theme.subtext)
            VStack(alignment: .leading, spacing: 1) {
                Text(calculation.text)
                    .font(.system(size: 13 * scale, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
                    .foregroundStyle(model.theme.text)
                Text("⏎ copy")
                    .font(.system(size: 9.5 * scale, weight: .semibold).monospaced())
                    .foregroundStyle(model.theme.subtext)
            }
            .frame(maxWidth: 190 * scale, alignment: .leading)
        }
        .padding(.horizontal, 9 * scale)
        .padding(.vertical, 6 * scale)
        .background(RoundedRectangle(cornerRadius: MakiRadius.row * scale)
            .fill(selected ? model.theme.selectionSurface : model.theme.raisedSurface))
        .overlay(RoundedRectangle(cornerRadius: MakiRadius.row * scale)
            .stroke(selected ? model.theme.accent : model.theme.border,
                    lineWidth: selected ? 2 : 1))
        .contentShape(Rectangle())
        .help("Calculation — ⏎ copies the result")
    }

    private var emptyApplicationMessage: String {
        if model.isLoadingApplications { return "Looking for installed applications…" }
        if model.query.isEmpty { return "No applications found in /Applications or ~/Applications" }
        return "No installed application matches"
    }

    private func applicationTile(_ application: InstalledApplication,
                                 selected: Bool) -> some View {
        HStack(spacing: 8 * scale) {
            if let icon = model.applicationIcons[application.id] {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 28 * scale, height: 28 * scale)
            } else {
                Image(systemName: "app.dashed")
                    .font(.system(size: 22 * scale))
                    .frame(width: 28 * scale, height: 28 * scale)
                    .foregroundStyle(model.theme.subtext)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(application.name)
                    .font(.system(size: 12 * scale, weight: .semibold))
                    .lineLimit(1)
                    .foregroundStyle(model.theme.text)
                Text(application.executable)
                    .font(.system(size: 9.5 * scale).monospaced())
                    .lineLimit(1)
                    .foregroundStyle(model.theme.subtext)
            }
            .frame(maxWidth: 190 * scale, alignment: .leading)
        }
        .padding(.horizontal, 9 * scale)
        .padding(.vertical, 6 * scale)
        .background(RoundedRectangle(cornerRadius: MakiRadius.row * scale)
            .fill(selected ? model.theme.selectionSurface : model.theme.raisedSurface))
        .overlay(RoundedRectangle(cornerRadius: MakiRadius.row * scale)
            .stroke(selected ? model.theme.accent : model.theme.border,
                    lineWidth: selected ? 2 : 1))
        .contentShape(Rectangle())
        .help("\(application.name) — \(application.path)")
    }

    // MARK: - Groups column (G3)

    /// The nine groups down the side of the palette. Clicking one points the
    /// ticks at its members; its buttons recall or reset it. It stays visible in
    /// both modes, so a group being edited keeps its ticks while searching.
    private var groupsColumn: some View {
        let rows = PaletteGroupVisibility.rows(model.groupRows,
                                               showsEmpty: model.showsEmptyGroups)
        return ScrollView {
            VStack(spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: "square.on.square").font(.system(size: 10 * scale))
                    Text("GROUPS")
                        .font(.system(size: 10 * scale, weight: .bold))
                        .tracking(0.6)
                    Spacer()
                }
                .foregroundStyle(model.theme.subtext)
                .padding(.horizontal, 10)
                .padding(.top, 4)
                .padding(.bottom, 4)

                if rows.isEmpty {
                    Text("No groups with windows")
                        .font(.system(size: 10 * scale))
                        .foregroundStyle(model.theme.subtext)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 10)
                        .padding(.top, 2)
                } else {
                    ForEach(rows) { row in
                        groupRow(row)
                    }
                }
            }
            .padding(.vertical, 8)
        }
        .frame(width: PaletteLayoutEngine.groupColumnWidth, alignment: .top)
        .frame(maxHeight: .infinity)
        .background(model.theme.raisedSurface.opacity(0.45))
    }

    private func groupRow(_ row: PaletteGroupRow) -> some View {
        let isSelected = model.selectedGroupSlot == row.slot
        let isPending = model.groupPendingReset == row.slot
        return VStack(alignment: .leading, spacing: 5) {
            // The tap lives on the top line only, so the Recall/Reset buttons
            // below it keep their own, unambiguous clicks.
            Button { onSelectGroup(row.slot) } label: {
                HStack(spacing: 8) {
                    Text("\(row.slot)")
                        .font(.system(size: 12 * scale, weight: .bold).monospacedDigit())
                        .frame(width: 16, alignment: .leading)
                        .foregroundStyle(model.theme.text)
                    // Filled when this group is the scene on screen (T15), clear
                    // otherwise, so the row keeps its width either way.
                    Circle()
                        .fill(row.isOnScreen ? model.theme.accent : Color.clear)
                        .frame(width: 5 * scale, height: 5 * scale)
                        .help(row.isOnScreen ? "On screen now" : "")
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.displayName)
                            .font(.system(size: 12 * scale, weight: .medium))
                            .lineLimit(1)
                            .foregroundStyle(model.theme.text)
                        Text("⌃⌥\(row.slot)")
                            .font(.system(size: 9.5 * scale).monospaced())
                            .foregroundStyle(model.theme.subtext)
                    }
                    Spacer(minLength: 4)
                    Text("\(row.memberCount)")
                        .font(.system(size: 11 * scale, weight: .semibold).monospacedDigit())
                        .foregroundStyle(row.memberCount > 0 ? model.theme.text
                                                             : model.theme.subtext.opacity(0.55))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isSelected {
                HStack(spacing: 6) {
                    columnButton("Recall", symbol: "arrow.up.left.and.arrow.down.right") {
                        onRecallGroup(row.slot)
                    }
                    columnButton(isPending ? "Confirm" : "Reset",
                                 symbol: isPending ? "exclamationmark.triangle.fill" : "trash") {
                        onResetGroup(row.slot)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: MakiRadius.row)
            .fill(isSelected ? model.theme.selectionSurface : Color.clear))
        .overlay(alignment: .leading) {
            // Same second cue as the Settings sidebar: the selected group is
            // also filled, so the accent is never the only signal.
            if isSelected {
                Capsule()
                    .fill(model.theme.accent)
                    .frame(width: 3, height: 18)
                    .padding(.leading, 2)
            }
        }
        .makiHoverWash(model.theme.selectionSurface.opacity(0.3),
                       radius: MakiRadius.row, isEnabled: !isSelected)
        .padding(.horizontal, 6)
        .help("\(row.displayName) — click to edit its members, then Recall")
    }

    private func columnButton(_ title: String, symbol: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 10 * scale))
                Text(title).font(.system(size: 11 * scale, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: MakiRadius.control).fill(model.theme.surface))
            .foregroundStyle(title == "Confirm" ? model.theme.danger : model.theme.text)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Actions column (T63)

    /// The keys, the status line and the layout commands that used to sit under
    /// the grid, now a column on the right with the shape of the groups one.
    /// Its contents follow the mode; its width never does, so changing mode
    /// cannot make the grid jump.
    private var actionsColumn: some View {
        // The strip variant keeps every command, with the words in the tooltip.
        let compact = model.metrics.actionColumnWidth < PaletteLayoutEngine.actionColumnWidth
        return ScrollView {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: "command").font(.system(size: 10 * scale))
                    Text("ACTIONS")
                        .font(.system(size: 10 * scale, weight: .bold))
                        .tracking(0.6)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(model.theme.subtext)
                .padding(.bottom, 2)

                ForEach(hintKeys.indices, id: \.self) { index in
                    hintRow(hintKeys[index].key, hintKeys[index].label, compact: compact)
                }

                Rectangle()
                    .fill(model.theme.border.opacity(0.5))
                    .frame(height: 1)
                    .padding(.vertical, 2)

                status

                if model.appSelection == nil {
                    VStack(spacing: 3) {
                        commandButton("Tile", symbol: "square.grid.3x3", compact: compact) { onLayoutCommand(.tile) }
                        commandButton("Golden", symbol: "circle.hexagongrid", compact: compact) { onLayoutCommand(.goldenSpiral) }
                        commandButton("Content", symbol: "rectangle.3.group", compact: compact) { onLayoutCommand(.content) }
                        commandButton("Auto", symbol: "wand.and.stars", compact: compact) { onLayoutCommand(.auto) }
                        commandButton("Focus", symbol: "eye", compact: compact) { onLayoutCommand(.focus) }
                    }
                    .padding(.top, 4)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .frame(width: model.metrics.actionColumnWidth, alignment: .top)
        .frame(maxHeight: .infinity)
        .background(model.theme.raisedSurface.opacity(0.35))
    }

    /// The keys of the mode in force, one per row. The hints are decorative for
    /// VoiceOver: the buttons next to them keep their own labels.
    private var hintKeys: [(key: String, label: String)] {
        if model.mode == .browse {
            return [("⏎", "open"), ("⌥Q", "close"), ("⌥⇧Q", "quit"),
                    ("⌥M", "minimize"), ("⌥K", "keep sharp"), ("1…9", "group"),
                    ("⌥Space", "search")]
        }
        if model.appSelection != nil {
            return [("←→", "apps"), ("↓", "windows"), ("⏎", "launch"), ("esc", "close")]
        }
        var rows: [(key: String, label: String)] = [("↑↓", "choose")]
        if !model.matchingApplications.isEmpty { rows.append(("↑", "apps")) }
        rows.append(("⏎", "open"))
        rows.append(("⌥Space", "next"))
        rows.append(("esc", "close"))
        return rows
    }

    private func hintRow(_ key: String, _ label: String, compact: Bool) -> some View {
        HStack(spacing: 6) {
            Text(key)
                .font(.system(size: 10.5 * scale, weight: .semibold))
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .frame(minWidth: 34, alignment: .center)
                .background(RoundedRectangle(cornerRadius: MakiRadius.keycap).fill(model.theme.surface))
                .foregroundStyle(model.theme.text)
            if compact == false {
                Text(label)
                    .font(.system(size: 11 * scale))
                    .foregroundStyle(model.theme.subtext)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .help("\(key) \(label)")
        .accessibilityHidden(true)
    }

    /// What the commands will act on, or what is being edited.
    private var status: some View {
        Group {
            if let selection = model.appSelection,
               selection < model.matchingApplications.count {
                Text(model.matchingApplications[selection].name)
                    .font(.system(size: 11 * scale, weight: .semibold))
                    .foregroundStyle(model.theme.text)
            } else if let slot = model.selectedGroupSlot {
                let name = model.groupRows.first { $0.slot == slot }?.displayName ?? "Group \(slot)"
                Text("Editing \(name) · \(model.selectedIDs.count)")
                    .font(.system(size: 11 * scale, weight: .semibold))
                    .foregroundStyle(model.theme.text)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.selectedIDs.isEmpty
                         ? "Layouts act on the windows in view"
                         : "Layouts act on the ticked windows")
                        .font(.system(size: 11 * scale))
                        .foregroundStyle(model.theme.subtext)
                    if !model.veilIDs.isEmpty {
                        Text("\(model.veilIDs.count) kept sharp")
                            .font(.system(size: 11 * scale, weight: .semibold))
                            .foregroundStyle(model.theme.text)
                    }
                }
            }
        }
        .lineLimit(2)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 1)
    }

    private func commandButton(_ title: String, symbol: String? = nil,
                               compact: Bool = false,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 10 * scale)) }
                if compact == false {
                    Text(title).font(.system(size: 11 * scale, weight: .semibold))
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: compact ? .center : .leading)
            .background(RoundedRectangle(cornerRadius: MakiRadius.control).fill(model.theme.surface))
            .foregroundStyle(model.theme.text)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .help(title)
    }

    /// Click (or VoiceOver press) on a card: ⌥-click keeps the window sharp under
    /// the focus dim and leaves the palette open, so several windows can be
    /// picked in one visit (T62). In browse mode, with a group being edited, a
    /// click adds or removes the window from it; otherwise it opens the window
    /// (which is what a click on a search result should always do).
    private func chooseCard(_ window: ActionableWindow) {
        let optionHeld = NSApp.currentEvent?
            .modifierFlags.contains(.option)
            ?? NSEvent.modifierFlags.contains(.option)
        if model.mode == .browse, optionHeld {
            onToggleVeilWindow(window.id)
            return
        }
        if model.mode == .browse, model.selectedGroupSlot != nil {
            onToggleGroupMember(window.id)
        } else {
            onActivate(window.id)
        }
    }

    private func activateSelection() {
        if model.calculation != nil, model.calculationSelected {
            onActivateCalculation()
            return
        }
        if let selection = model.appSelection,
           selection < model.matchingApplications.count {
            onLaunchApplication(model.matchingApplications[selection].id)
            return
        }
        let list = model.filtered
        if model.selection < list.count { onActivate(list[model.selection].id) }
    }

}

/// The sizes of the label block under a preview (T56). Kept pure and apart from
/// the view so the rule — app name a little larger than the title, icon growing
/// with the card but bounded — can be checked without rendering a card.
enum PaletteCardLabel {
    /// The window title: the smaller of the two lines, still semibold.
    static func titleSize(fontSize: CGFloat) -> CGFloat {
        fontSize * 0.95
    }

    /// The app name: deliberately a little larger than the title (T56).
    static func appNameSize(fontSize: CGFloat) -> CGFloat {
        fontSize * 1.08
    }

    /// The app icon beside the lines: it follows the card's font up to 36 pt and
    /// gives way on a card narrowed to the floor, so the name is not squeezed
    /// into a couple of letters.
    static func iconSize(fontSize: CGFloat, thumbnailWidth: CGFloat) -> CGFloat {
        max(18, min(30 * (fontSize / 12), 36, thumbnailWidth * 0.18))
    }
}

/// A single preview card. Its own `View` so SwiftUI can skip re-rendering the
/// cards whose inputs did not change when only the selection moves — keeping the
/// thumbnails steady (no flicker).
private struct PaletteCard: View {
    let window: ActionableWindow
    let preview: NSImage?
    let showPreview: Bool
    let tinted: Bool
    let selected: Bool
    let layoutSelected: Bool
    /// In the focus dim's keep-sharp set (T62).
    let keptSharp: Bool
    let metrics: PaletteMetrics
    let theme: PaletteTheme
    /// The groups this window belongs to, shown as number badges; the one being
    /// edited is highlighted.
    let groupSlots: [Int]
    let editedSlot: Int?

    /// Minimised windows are drawn faded so their off-screen state is visible
    /// even when a (stale) preview is present.
    private var dimmed: Bool { window.state != .normal }
    /// The neutral background used when the per-app tint is off (T12).
    private var surfaceTint: Color {
        tinted ? Color(nsColor: window.color) : theme.surface
    }
    private var glyphTint: Color {
        tinted ? appTint : theme.subtext
    }
    /// Dark themes need a brighter per-app edge: the original palette colour
    /// can be too close to the card background, especially for blue and purple.
    /// Preserve its hue while lifting only the dark-theme presentation colour.
    private var appTint: Color {
        guard theme.isDark,
              let color = window.color.usingColorSpace(.sRGB)
        else { return Color(nsColor: window.color) }

        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0
        color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return Color(nsColor: NSColor(
            hue: hue,
            saturation: min(saturation, 0.72),
            brightness: max(brightness, 0.96),
            alpha: 1
        ))
    }

    var body: some View {
        VStack(spacing: 8 * (metrics.fontSize / 12)) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(surfaceTint.opacity(dimmed ? 0.06 : 0.12))
                if showPreview, let preview {
                    Image(nsImage: preview)
                        .resizable()
                        .interpolation(.medium)
                        .aspectRatio(contentMode: .fit)
                        .padding(6)
                        .opacity(dimmed ? 0.45 : 1)
                } else if let icon = window.icon {
                    // No live thumbnail (minimised / off-screen / permission):
                    // show the app's real icon instead of a generic glyph.
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: metrics.iconSize * 2, height: metrics.iconSize * 2)
                        .opacity(dimmed ? 0.7 : 0.9)
                } else {
                    Image(systemName: window.state == .minimized ? "dock.rectangle" : "macwindow")
                        .font(.system(size: metrics.iconSize * 1.5))
                        .foregroundStyle(glyphTint)
                        .opacity(dimmed ? 0.55 : 1)
                }
            }
            // The box keeps the screen's proportions (T15), so a preview is
            // never stretched into an over-wide or over-tall ribbon.
            .frame(width: metrics.thumbnailWidth, height: metrics.thumbnailHeight)
            // A minimised window gets a hatched overlay.
            .overlay { if dimmed { DiagonalHatch(color: theme.subtext.opacity(0.22)) } }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(alignment: .topTrailing) { stateBadge }
            .overlay(alignment: .topLeading) { selectionTick }
            .overlay(alignment: .bottomLeading) { groupBadges }
            .overlay(alignment: .bottomTrailing) { keptSharpBadge }
            // The app icon sits beside the name, not over the thumbnail (T56):
            // the preview belongs to the window, the icon identifies the app.
            HStack(alignment: .center, spacing: 8 * (metrics.fontSize / 12)) {
                appIconLabel
                VStack(alignment: .leading, spacing: 1 * (metrics.fontSize / 12)) {
                    Text(window.title.isEmpty ? window.appName : window.title)
                        .font(.system(size: PaletteCardLabel.titleSize(fontSize: metrics.fontSize),
                                      weight: .semibold))
                        .lineLimit(1)
                        .foregroundStyle(theme.text)
                    // The app name is the larger of the two lines, as asked in
                    // T56, and the only one that stays whole at the edges.
                    Text(window.appName)
                        .font(.system(size: PaletteCardLabel.appNameSize(fontSize: metrics.fontSize),
                                      weight: .medium))
                        .lineLimit(1)
                        .foregroundStyle(theme.subtext)
                        .help(window.appName)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(width: metrics.thumbnailWidth, alignment: .leading)
        }
        .padding(10 * (metrics.fontSize / 12))
        .background(RoundedRectangle(cornerRadius: MakiRadius.panel)
            .fill(selected ? theme.surfaceSelected : (tinted ? appTint.opacity(0.10) : theme.raisedSurface)))
        .overlay(RoundedRectangle(cornerRadius: MakiRadius.panel)
            .stroke(selected ? theme.accent : (layoutSelected ? theme.border : (tinted ? appTint.opacity(theme.isDark ? 0.82 : 0.42) : .clear)),
                    lineWidth: selected ? 3 : 2))
    }

    /// Tick shown on the cards of the group being edited (G3), top-left so it
    /// never collides with the state badge. Without a group there is no tick:
    /// the palette is then just a window switcher.
    @ViewBuilder private var selectionTick: some View {
        if layoutSelected, editedSlot != nil {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: metrics.badgeSymbolSize + 5, weight: .bold))
                .foregroundStyle(theme.accent)
                .padding(6)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(theme.border, lineWidth: 1))
                .padding(6)
        }
    }

    /// The focus dim's keep-sharp mark (T62), bottom-right: the corner left
    /// free by the group badges and the state badge.
    @ViewBuilder private var keptSharpBadge: some View {
        if keptSharp {
            Image(systemName: "eye.fill")
                .font(.system(size: metrics.badgeSymbolSize + 2, weight: .bold))
                .foregroundStyle(theme.accent)
                .padding(6)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(theme.border, lineWidth: 1))
                .padding(7)
                .help("Kept sharp by the focus dim")
        }
    }

    /// The group numbers this window belongs to, bottom-left, so a glance says
    /// which groups a recall would bring along with it. The group being edited
    /// (if any) is filled with the accent colour.
    @ViewBuilder private var groupBadges: some View {
        if !groupSlots.isEmpty {
            HStack(spacing: 3) {
                ForEach(groupSlots, id: \.self) { slot in
                    let editing = slot == editedSlot
                    Text("\(slot)")
                        .font(.system(size: metrics.badgeSymbolSize + 1, weight: .bold).monospacedDigit())
                        .foregroundStyle(editing ? theme.background : theme.text)
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(editing ? theme.accent : theme.surface, in: RoundedRectangle(cornerRadius: MakiRadius.field))
                        .overlay(RoundedRectangle(cornerRadius: MakiRadius.field).stroke(theme.border, lineWidth: 1))
                }
            }
            .padding(7)
            .help(groupSlots.map { "Group \($0)" }.joined(separator: ", "))
        }
    }

    /// State indicator (T5): minimised. Top-right, so it never collides with
    /// the group badges in the bottom-left (T3).
    @ViewBuilder private var stateBadge: some View {
        switch window.state {
        case .normal:
            EmptyView()
        case .minimized:
            badge(symbol: "dock.rectangle", label: "Minimized")
        case .unavailable:
            badge(symbol: "clock", label: "Temporarily unavailable")
        }
    }

    /// The side the icon takes beside the two text lines (T56). It grows with
    /// the card but not without a limit, so a full-screen card keeps the name
    /// readable instead of hiding it behind a huge symbol; on a card narrowed to
    /// the floor it shrinks rather than leaving the name two letters wide.
    private var infoIconSize: CGFloat {
        PaletteCardLabel.iconSize(fontSize: metrics.fontSize,
                                  thumbnailWidth: metrics.thumbnailWidth)
    }

    /// The owning app's icon (T3), left of the title and the app name. A window
    /// with no icon keeps the row height with a generic glyph.
    @ViewBuilder private var appIconLabel: some View {
        Group {
            if let icon = window.icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .overlay(RoundedRectangle(cornerRadius: infoIconSize * 0.22)
                        .stroke(theme.border.opacity(0.55), lineWidth: 0.5))
            } else {
                Image(systemName: window.state == .minimized ? "dock.rectangle" : "macwindow")
                    .font(.system(size: infoIconSize * 0.8))
                    .foregroundStyle(glyphTint)
            }
        }
        .frame(width: infoIconSize, height: infoIconSize)
        .opacity(dimmed ? 0.7 : 1)
        // The app name is right beside it: reading it twice would be noise.
        .accessibilityHidden(true)
        .help(window.appName)
    }

    private func badge(symbol: String, label: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: metrics.badgeSymbolSize, weight: .semibold))
            .foregroundStyle(theme.text)
            .padding(5)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(theme.border, lineWidth: 1))
            .padding(6)
            .help(label)
    }
}

/// Light diagonal stripes marking a minimised window (T5).
private struct DiagonalHatch: View {
    let color: Color
    var body: some View {
        Canvas { context, size in
            let spacing: CGFloat = 9
            var x = -size.height
            while x < size.width {
                var path = Path()
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                context.stroke(path, with: .color(color), lineWidth: 1)
                x += spacing
            }
        }
        .allowsHitTesting(false)
    }
}
