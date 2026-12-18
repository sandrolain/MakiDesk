import Carbon.HIToolbox
import XCTest
@testable import MakiDesk

/// Stands in for Carbon, including its refusal of a combination already held.
private final class FakeHotKeys {
    var live: [EventHotKeyRef: ShortcutBinding] = [:]
    var taken: Set<ShortcutBinding> = []
    private var next = 1

    var registrar: ShortcutManager.Registrar {
        ShortcutManager.Registrar(
            register: { key, modifiers, _ in
                let binding = ShortcutBinding(keyCode: Int(key), modifiers: Int(modifiers))
                if self.taken.contains(binding) || self.live.values.contains(binding) {
                    return (OSStatus(eventHotKeyExistsErr), nil)
                }
                let ref = EventHotKeyRef(bitPattern: self.next)!
                self.next += 1
                self.live[ref] = binding
                return (noErr, ref)
            },
            unregister: { self.live[$0] = nil }
        )
    }
}

final class ShortcutManagerTests: XCTestCase {
    private let hold = ShortcutBinding(keyCode: kVK_ANSI_H, modifiers: ShortcutDefinitions.ctrlOpt)
    private let keys = FakeHotKeys()

    private func manager() -> ShortcutManager {
        let manager = ShortcutManager(registrar: keys.registrar) { _ in }
        manager.start(bindings: .defaults)
        _ = manager.registerPeekHold(onPress: {}, onRelease: {})
        return manager
    }

    private var holdIsLive: Bool { keys.live.values.contains(hold) }

    func testAPreferenceChangeKeepsTrackOfThePeekHold() {
        let manager = manager()
        manager.setSuspended(false, keeping: ["panel.notes"])
        XCTAssertTrue(holdIsLive)
        XCTAssertEqual(manager.failedCount, 0)
        manager.setSuspended(true, keeping: ["panel.notes"])
        XCTAssertFalse(holdIsLive, "the hold must still be suspendable")
        manager.setSuspended(true, keeping: [])
        manager.setSuspended(false, keeping: [])
        XCTAssertTrue(holdIsLive)
    }

    func testARefusedPeekHoldIsRetriedAtTheNextChange() {
        let manager = manager()
        manager.setSuspended(true, keeping: [])
        keys.taken = [hold]
        manager.setSuspended(false, keeping: [])
        XCTAssertFalse(holdIsLive)
        keys.taken = []
        manager.setSuspended(false, keeping: ["panel.notes"])
        XCTAssertTrue(holdIsLive)
    }
}
