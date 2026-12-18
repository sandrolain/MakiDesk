import AppKit
import Carbon.HIToolbox
import XCTest
@testable import MakiDesk

@MainActor
final class SwitcherReleaseTests: XCTestCase {
    func testTheDefaultWaitsForOptionOnly() {
        for backwards in [false, true] {
            let held = WindowPalette.holdModifiers(for: .defaults, backwards: backwards)
            XCTAssertEqual(held, optionKey)
        }
        XCTAssertFalse(WindowPalette.releasesSwitcher([.option, .shift], holding: optionKey))
        XCTAssertTrue(WindowPalette.releasesSwitcher(.shift, holding: optionKey))
    }

    func testAnOverrideWithoutOptionWaitsForItsOwnModifier() {
        var bindings = ShortcutBindings.defaults
        bindings.set(ShortcutBinding(keyCode: kVK_Tab, modifiers: controlKey), for: "panel.switcher")
        let held = WindowPalette.holdModifiers(for: bindings, backwards: false)
        XCTAssertEqual(held, controlKey)
        XCTAssertFalse(WindowPalette.releasesSwitcher([.control, .shift], holding: held))
        XCTAssertFalse(WindowPalette.releasesSwitcher(.control, holding: held))
        XCTAssertTrue(WindowPalette.releasesSwitcher([], holding: held))
    }

    func testADisabledRowFallsBackToOption() {
        var bindings = ShortcutBindings.defaults
        bindings.disable("panel.switcher")
        XCTAssertEqual(WindowPalette.holdModifiers(for: bindings, backwards: false), optionKey)
    }
}
