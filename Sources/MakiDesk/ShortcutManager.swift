import AppKit
import Carbon.HIToolbox

// Carbon hot keys: consume the event, need no Input Monitoring permission.
//
// Two kinds of binding live here: the fixed table of window / palette / group
// actions, and hot keys registered on demand with separate press and release
// handlers — the peek's hold key (T16).
final class ShortcutManager {
    static let signature = OSType(0x4F524244)   // "ORBD"

    /// The two Carbon calls, injectable so tests own no real hot key.
    struct Registrar {
        var register: (_ key: UInt32, _ modifiers: UInt32, _ id: EventHotKeyID) -> (OSStatus, EventHotKeyRef?)
        var unregister: (EventHotKeyRef) -> Void

        static let carbon = Registrar(
            register: { key, modifiers, id in
                var ref: EventHotKeyRef?
                let status = RegisterEventHotKey(key, modifiers, id, GetApplicationEventTarget(), 0, &ref)
                return (status, ref)
            },
            unregister: { UnregisterEventHotKey($0) }
        )
    }

    private let registrar: Registrar

    private var hotKeys: [EventHotKeyRef] = []
    fileprivate var actions: [UInt32: WindowController.ShortcutAction] = [:]
    /// Press and release handlers for on-demand hot keys, by id.
    fileprivate var pressHandlers: [UInt32: () -> Void] = [:]
    fileprivate var releaseHandlers: [UInt32: () -> Void] = [:]
    private var dynamicKeys: [UInt32: EventHotKeyRef] = [:]
    private var nextDynamicID: UInt32 = 1000
    /// While the terminal helper is frontmost the table is suspended except
    /// for the rows that must stay reachable from inside it.
    private var isSuspended = false
    private var keptIDs: Set<String> = []
    /// The peek's hold key is dynamic, so suspension has to take it away and
    /// put it back separately from the table. The handlers are kept while the
    /// key is away; `id` is nil whenever nothing is registered.
    private var peekHold: (id: UInt32?, press: () -> Void, release: () -> Void)?
    private var handlerRef: EventHandlerRef?
    fileprivate let handler: (WindowController.ShortcutAction) -> Void

    /// Hot keys currently owned: the table's rows plus the on-demand ones, so a
    /// reload cannot forget the dynamic keys that survive it.
    var registeredCount: Int { hotKeys.count + dynamicKeys.count }
    /// Rows blocked in the table plus on-demand registrations refused so far.
    var failedCount: Int { blockedShortcutIDs.count + failedDynamicCount }
    private var failedDynamicCount = 0

    init(registrar: Registrar = .carbon,
         handler: @escaping (WindowController.ShortcutAction) -> Void) {
        self.registrar = registrar
        self.handler = handler
    }

    static let ctrlOpt = ShortcutDefinitions.ctrlOpt

    /// The registered rows: every global definition, in catalog order.
    private static let bindings: [ShortcutDefinition] = ShortcutDefinitions.global

    /// Rows whose hot key could not be registered because another app owns it.
    /// The menu remains the fallback and the catalog says so (T53).
    private(set) var blockedShortcutIDs: Set<String> = []
    /// Rows the user turned off; they own no hot key at all.
    private(set) var disabledShortcutIDs: Set<String> = []
    /// The table in force, for diagnostics and for the menu labels.
    private(set) var currentBindings = ShortcutBindings.defaults

    /// The key a command shows and uses. Menus pass the table in force, so a
    /// remapped row updates as soon as the store changes (T53).
    static func display(for action: WindowController.ShortcutAction,
                        bindings: ShortcutBindings = .defaults) -> String? {
        bindings.display(forAction: action)
    }

    var blockedTitles: [String] {
        ShortcutDefinitions.global
            .filter { blockedShortcutIDs.contains($0.id) }
            .map(\.title)
    }

    func start(bindings: ShortcutBindings) {
        installHandlerIfNeeded()
        reload(bindings)
    }

    /// Re-registers every row from `bindings`. Called once at launch and again
    /// after each change, so a remapped combination works without a restart
    /// (T53). A row that fails here is reported as blocked and keeps the menu
    /// as its way in.
    func reload(_ bindings: ShortcutBindings) {
        installHandlerIfNeeded()
        hotKeys.forEach(registrar.unregister)
        hotKeys.removeAll()
        actions.removeAll()
        blockedShortcutIDs.removeAll()
        disabledShortcutIDs.removeAll()
        currentBindings = bindings

        for (index, definition) in Self.bindings.enumerated() {
            let id = UInt32(index + 1)
            if bindings.isDisabled(definition.id) {
                disabledShortcutIDs.insert(definition.id)
                continue
            }
            if isSuspended, keptIDs.contains(definition.id) == false { continue }
            guard let binding = bindings.binding(for: definition.id),
                  let action = definition.action else { continue }
            let (status, ref) = registrar.register(
                UInt32(binding.keyCode), UInt32(binding.normalized.modifiers),
                EventHotKeyID(signature: Self.signature, id: id)
            )
            if status == noErr, let ref {
                hotKeys.append(ref)
                actions[id] = action
            } else {
                blockedShortcutIDs.insert(definition.id)
            }
        }
        MakiLog.shortcuts.notice("hotkeys registered=\(self.registeredCount, privacy: .public) blocked=\(self.failedCount, privacy: .public) off=\(self.disabledShortcutIDs.count, privacy: .public)")
    }

    /// Leaves only `kept` registered while `suspended` is true. The terminal
    /// helper is a real app with the keyboard: its own two keys must still
    /// work, everything else belongs to the shell.
    func setSuspended(_ suspended: Bool, keeping kept: Set<String>) {
        guard suspended != isSuspended || kept != keptIDs else { return }
        isSuspended = suspended
        keptIDs = kept
        reload(currentBindings)
        syncPeekHold()
    }

    /// Makes the peek's hold key match the suspension state. Safe to repeat: a
    /// second registration of a live combination is refused by Carbon.
    private func syncPeekHold() {
        guard let hold = peekHold else { return }
        if isSuspended {
            unregister(hold.id)
            peekHold?.id = nil
        } else if hold.id == nil {
            // A refusal keeps the handlers, so the next change tries again.
            peekHold?.id = register(key: kVK_ANSI_H, modifiers: Self.ctrlOpt,
                                    onPress: hold.press, onRelease: hold.release)
        }
    }

    /// Whether the system will let us own this combination right now. It
    /// registers and immediately unregisters, so the answer is the one a
    /// `reload` would get; the recorder asks before saving anything.
    func canRegister(_ binding: ShortcutBinding) -> Bool {
        let (status, ref) = registrar.register(
            UInt32(binding.keyCode), UInt32(binding.normalized.modifiers),
            EventHotKeyID(signature: Self.signature, id: 0)
        )
        guard status == noErr, let ref else { return false }
        registrar.unregister(ref)
        return true
    }

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                          eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                          eventKind: UInt32(kEventHotKeyReleased)),
        ]
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID
                )
                let manager = Unmanaged<ShortcutManager>.fromOpaque(userData).takeUnretainedValue()
                switch GetEventKind(event) {
                case UInt32(kEventHotKeyPressed):
                    if let action = manager.actions[hotKeyID.id] {
                        manager.handler(action)
                    } else {
                        manager.pressHandlers[hotKeyID.id]?()
                    }
                case UInt32(kEventHotKeyReleased):
                    manager.releaseHandlers[hotKeyID.id]?()
                default:
                    break
                }
                return noErr
            },
            2, &specs,
            Unmanaged.passUnretained(self).toOpaque(),
            &handlerRef
        )
    }

    // MARK: - On-demand hot keys (press and release)

    /// Registers one more hot key after `start()`, with separate press and
    /// release handling. Returns an id to `unregister(_:)` with, or nil when the
    /// combination is taken (by another app, or by our own table).
    @discardableResult
    func register(key: Int, modifiers: Int, onPress: @escaping () -> Void,
                  onRelease: (() -> Void)? = nil) -> UInt32? {
        let id = nextDynamicID
        let (status, ref) = registrar.register(
            UInt32(key), UInt32(modifiers),
            EventHotKeyID(signature: Self.signature, id: id)
        )
        guard status == noErr, let ref else {
            failedDynamicCount += 1
            return nil
        }
        nextDynamicID += 1
        dynamicKeys[id] = ref
        pressHandlers[id] = onPress
        if let onRelease { releaseHandlers[id] = onRelease }
        return id
    }

    /// Removes a hot key added with `register(key:modifiers:onPress:onRelease:)`.
    func unregister(_ id: UInt32?) {
        guard let id, let ref = dynamicKeys.removeValue(forKey: id) else { return }
        registrar.unregister(ref)
        pressHandlers[id] = nil
        releaseHandlers[id] = nil
    }

    /// Registers Esc for as long as it is needed — the peek (T16) intercepts it
    /// only while its overlay is on screen, never the rest of the time.
    func registerEscape(_ onPress: @escaping () -> Void) -> UInt32? {
        register(key: kVK_Escape, modifiers: 0, onPress: onPress)
    }

    /// The peek's hold key (T16): ⌃⌥H. Press shows the overlay, release takes it
    /// away, so it is the one binding that needs both halves of the press.
    func registerPeekHold(onPress: @escaping () -> Void,
                          onRelease: @escaping () -> Void) -> UInt32? {
        unregister(peekHold?.id)
        peekHold = (id: nil, press: onPress, release: onRelease)
        syncPeekHold()
        return peekHold?.id
    }

    deinit {
        hotKeys.forEach(registrar.unregister)
        dynamicKeys.values.forEach(registrar.unregister)
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}
