import Carbon.HIToolbox
import XCTest
@testable import MakiDesk

/// T53: the single shortcut table, the rule between families, and the catalog
/// generated from it.
final class ShortcutDefinitionsTests: XCTestCase {
    private var globalDefinitions: [ShortcutDefinition] {
        ShortcutDefinitions.all.filter(\.isGlobal)
    }

    func testEveryGlobalRowHasAKeyAndAnAction() {
        for definition in ShortcutDefinitions.all {
            if definition.isGlobal {
                XCTAssertNotNil(definition.keyCode, definition.id)
                XCTAssertNotNil(definition.action, definition.id)
                XCTAssertFalse(definition.display.isEmpty, definition.id)
            } else {
                XCTAssertNil(definition.keyCode, definition.id)
                XCTAssertNil(definition.action, definition.id)
                XCTAssertFalse(definition.display.isEmpty, definition.id)
            }
        }
    }

    func testIdentifiersAreUnique() {
        let ids = ShortcutDefinitions.all.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    func testBaseCombinationsAreRegisteredOnce() {
        var seen = Set<String>()
        for definition in globalDefinitions {
            let combination = "\(definition.keyCode ?? -1)|\(definition.modifiers)"
            XCTAssertTrue(seen.insert(combination).inserted,
                          "duplicate hot key in \(definition.id)")
        }
    }

    func testGroupsStayOnDigitsAndTheModifierRuleHolds() {
        let recall = (1...9).compactMap { slot in
            ShortcutDefinitions.all.first { $0.action == .recallGroup(slot) }
        }
        XCTAssertEqual(recall.count, 9)
        XCTAssertEqual(recall.first?.modifiers, ShortcutDefinitions.ctrlOpt)
        XCTAssertEqual(recall.first?.display, "⌃⌥1")

        let assign = ShortcutDefinitions.all.first { $0.action == .assignToGroup(1) }
        XCTAssertEqual(assign?.display, "⌃⌥⇧1")
        for slot in 1...9 {
            let recall = ShortcutDefinitions.all.first { $0.action == .recallGroup(slot) }
            let assign = ShortcutDefinitions.all.first { $0.action == .assignToGroup(slot) }
            XCTAssertEqual(recall?.display, "⌃⌥\(slot)")
            XCTAssertEqual(assign?.display, "⌃⌥⇧\(slot)")
        }

        // Panels use ⌥; actions use ⌃⌥. A letter may repeat between families,
        // because the first and second levels group related commands.
        let panelKeys = ShortcutDefinitions.all
            .filter { $0.section == "Panels" }
            .map { $0.display }
        XCTAssertTrue(panelKeys.contains("⌃⌥V"))
        // Notes is a separate helper app, so it lives under the App section.
        let notes = ShortcutDefinitions.all.first { $0.id == "panel.notes" }
        XCTAssertEqual(notes?.section, "App")
        XCTAssertEqual(notes?.display, "⌃⌥N")
        let putAway = ShortcutDefinitions.all.first { $0.action == .putAwayFront }
        XCTAssertEqual(putAway?.display, "⌃⌥⇧V")
    }

    func testDisplayStrings() {
        XCTAssertEqual(ShortcutDisplay.string(keyCode: kVK_LeftArrow,
                                              modifiers: ShortcutDefinitions.ctrlOpt), "⌃⌥←")
        XCTAssertEqual(ShortcutDisplay.string(keyCode: kVK_Tab, modifiers: optionKey), "⌥⇥")
        XCTAssertEqual(ShortcutDisplay.string(keyCode: kVK_Space, modifiers: optionKey), "⌥Space")
        XCTAssertEqual(ShortcutDisplay.string(keyCode: 999, modifiers: 0), "Key 999")
    }

    func testSettingsAndShortcutsHaveTheirOwnKeys() {
        XCTAssertEqual(ShortcutManager.display(for: .openSettings), "⌃⌥,")
        XCTAssertEqual(ShortcutManager.display(for: .openKeyboardShortcuts), "⌃⌥/")
        XCTAssertEqual(ShortcutManager.display(for: .measureArea), "⌃⌥⇧M")
    }

    // MARK: - Families (S01)

    func testEveryGlobalRowBelongsToAFamily() {
        for definition in globalDefinitions {
            guard let family = definition.family else {
                return XCTFail("\(definition.id) is outside the three families")
            }
            XCTAssertTrue(definition.display.hasPrefix(family.display), definition.id)
        }
    }

    func testOptionCommandWithoutControlHasNoFamily() {
        XCTAssertNil(ShortcutFamily.family(of: optionKey | cmdKey))
    }

    /// `⌥` is the four panels opened all day and nothing else: the price of a
    /// new `⌥`+letter is a character taken from the keyboard (S01). Notes moved
    /// to `⌃⌥N` with its own helper app.
    func testOptionIsOnlyTheEverydayPanels() {
        let ids = ShortcutDefinitions.all
            .filter { $0.family == .panel }
            .map(\.id)
            .sorted()
        XCTAssertEqual(ids, ["panel.search", "panel.switcher", "panel.switcherBack"])
    }

    func testShiftMeansTheSecondLevel() {
        func display(_ action: WindowController.ShortcutAction) -> String? {
            ShortcutDefinitions.all.first { $0.action == action }?.display
        }
        XCTAssertEqual(display(.captureScreenshot), "⌃⌥⇧S")
        XCTAssertEqual(display(.recognizeText), "⌃⌥⇧O")
        XCTAssertEqual(display(.sampleColor), "⌃⌥⇧E")
        XCTAssertEqual(display(.measureArea), "⌃⌥⇧M")

        XCTAssertEqual(display(.putAwayFront), "⌃⌥⇧V")
        XCTAssertEqual(display(.showEverything), "⌃⌥⇧A")
        XCTAssertEqual(display(.undoStep), "⌃⌥⇧Z")
        XCTAssertEqual(display(.focusSelection), "⌃⌥⇧F")
        XCTAssertEqual(display(.applySuggestedLayout), "⌃⌥⇧↩")
    }

    /// The command box moved off ⌃Space, which macOS gives to the input source:
    /// no row may use ⌃ alone any more.
    func testNoRowUsesControlWithoutOption() {
        for definition in globalDefinitions {
            XCTAssertNotEqual(definition.modifiers, controlKey, definition.id)
        }
        XCTAssertEqual(ShortcutManager.display(for: .runCommand), "⌃⌥R")
        XCTAssertEqual(ShortcutManager.display(for: .newTimer), "⌃⌥T")
    }

    func testCatalogIsGeneratedFromTheTable() {
        let sections = ShortcutCatalog.sections()
        let rows = sections.flatMap(\.items)
        for definition in globalDefinitions {
            guard let row = rows.first(where: { $0.identifier == definition.id }) else {
                return XCTFail("missing catalog row for \(definition.id)")
            }
            XCTAssertEqual(row.title, definition.title)
            XCTAssertEqual(row.keys, definition.display)
        }
        // The local, in-panel rows survive because they are not hot keys.
        XCTAssertTrue(rows.contains { $0.title == "Paste the selected text" })
        XCTAssertTrue(rows.contains { $0.title == "Run the highlighted dropzone" })
    }

    func testBlockedRowsSayWhy() {
        let definition = ShortcutDefinitions.all.first { $0.action == .openSettings }!
        let sections = ShortcutCatalog.sections(blocked: [definition.id])
        let row = sections.flatMap(\.items).first { $0.identifier == definition.id }
        XCTAssertNotNil(row)
        XCTAssertTrue(row?.note?.contains("In use by another app") == true)
    }

    func testInformationalRowsExplainGestures() {
        let gestures = ShortcutDefinitions.all.filter { $0.isGlobal == false }
        XCTAssertTrue(gestures.contains { $0.display == "⌥ + drag" })
        XCTAssertTrue(gestures.contains { $0.display == "hold ⌃⌥H" })
        XCTAssertTrue(gestures.contains { $0.display == "⇧ + drag" })
    }

    // MARK: - In-panel keys (S03)

    /// The in-panel rows are prose no compiler checks; the vocabulary is what
    /// makes them testable. Every panel that takes the keyboard must give it
    /// back.
    func testEveryPanelCanBeDismissed() {
        let local = ShortcutCatalog.sections().filter { $0.scope != "Global" }
        XCTAssertEqual(local.count, 5, "the five local sections")
        for section in local {
            XCTAssertTrue(section.items.contains { $0.localKey == .cancel },
                          "\(section.title) has no Esc row")
        }
    }

    func testALocalKeyRowShowsItsSharedCombination() {
        for section in ShortcutCatalog.sections() {
            for item in section.items {
                guard let key = item.localKey else { continue }
                XCTAssertEqual(item.keys, key.keys, "\(section.title): \(item.title)")
            }
        }
    }

    func testTheLocalVocabularyUsesACombinationOnce() {
        let keys = LocalKey.allCases.map(\.keys)
        XCTAssertEqual(Set(keys).count, keys.count)
        XCTAssertEqual(LocalKey.accept.keys, "↩")
        XCTAssertEqual(LocalKey.cancel.keys, "Esc")
        XCTAssertEqual(LocalKey.acceptNew.keys, "⌘↩")
    }
}

extension ShortcutDefinitionsTests {
    func testTheTerminalKeepsOnlyTheWindowRows() {
        let kept = ShortcutDefinitions.windowShortcutIDs
        XCTAssertTrue(kept.contains("window.left"))
        XCTAssertTrue(kept.contains("window.fullScreen"))
        XCTAssertTrue(kept.contains("window.minimize"))
        XCTAssertFalse(kept.contains("panel.notes"))
        XCTAssertFalse(kept.contains("layout.grid"))
        for id in kept {
            XCTAssertEqual(ShortcutDefinitions.definition(id: id)?.section, "Window", id)
        }
    }
}
