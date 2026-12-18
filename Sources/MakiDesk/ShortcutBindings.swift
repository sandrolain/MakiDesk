import AppKit
import Carbon.HIToolbox
import Foundation

/// One key combination, in the Carbon terms `RegisterEventHotKey` wants (T53).
///
/// The value is what the user records and what `shortcuts.json` stores; the
/// display string is derived, so a remapped row cannot drift from its text.
struct ShortcutBinding: Codable, Hashable, Sendable {
    var keyCode: Int
    var modifiers: Int

    /// The four modifiers Carbon registers; anything else is dropped.
    static let modifierMask = controlKey | optionKey | shiftKey | cmdKey

    var normalized: ShortcutBinding {
        ShortcutBinding(keyCode: keyCode, modifiers: modifiers & Self.modifierMask)
    }

    var display: String {
        ShortcutDisplay.string(keyCode: keyCode, modifiers: normalized.modifiers)
    }

    /// The family of the prefix, used by the recorder to warn (S02).
    var family: ShortcutFamily? { ShortcutFamily.family(of: normalized.modifiers) }

    /// A global hot key needs ⌃ or ⌥: ⌘ alone would take a standard shortcut
    /// from the front app, and ⇧ alone would take ordinary typing.
    var hasGlobalModifier: Bool {
        normalized.modifiers & (controlKey | optionKey) != 0
    }

    /// Carbon masks from an AppKit event, so the recorder and the table speak
    /// the same language.
    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> Int {
        var result = 0
        if flags.contains(.control) { result |= controlKey }
        if flags.contains(.option) { result |= optionKey }
        if flags.contains(.shift) { result |= shiftKey }
        if flags.contains(.command) { result |= cmdKey }
        return result
    }
}

/// What a stored override says about one row: a new combination, or "off".
struct ShortcutOverride: Codable, Hashable, Sendable {
    var key: Int?
    var modifiers: Int?
    var disabled: Bool?

    init(binding: ShortcutBinding) {
        key = binding.keyCode
        modifiers = binding.modifiers
        disabled = nil
    }

    init(disabled: Bool) {
        key = nil
        modifiers = nil
        self.disabled = disabled ? true : nil
    }

    /// `nil` when the row is turned off: a disabled command has no combination.
    var binding: ShortcutBinding? {
        guard disabled != true, let key, let modifiers else { return nil }
        return ShortcutBinding(keyCode: key, modifiers: modifiers)
    }

    var isDisabled: Bool { disabled == true }
}

/// Why a combination cannot be used, in the words the recorder shows.
enum ShortcutValidationError: Equatable {
    case noKey
    case needsGlobalModifier
    case reserved(String)
    case conflict(String)
    /// A combination macOS keeps for itself (S02).
    case systemCombination(String)
    case unavailableBySystem
    case notSaved

    var message: String {
        switch self {
        case .noKey:
            return "Press a key after the modifiers."
        case .needsGlobalModifier:
            return "Use ⌃ or ⌥: ⌘ alone would take a shortcut from the front app."
        case let .reserved(reason):
            return reason
        case let .conflict(title):
            return "Already used by “\(title)”. The previous shortcut is still in use."
        case let .systemCombination(reason):
            return reason
        case .unavailableBySystem:
            return "Another app already owns this combination. The previous shortcut is still in use."
        case .notSaved:
            return "The shortcuts file could not be written. The previous shortcut is still in use."
        }
    }
}

enum ShortcutEditResult: Equatable {
    case applied
    case rejected(ShortcutValidationError)

    var error: ShortcutValidationError? {
        if case let .rejected(error) = self { return error }
        return nil
    }
}

/// What a load had to change so the file is self-consistent (Q01).
///
/// A file written by the app never holds two rows on the same combination, but
/// the file can be edited by hand and an older override can collide with a
/// newer default. The load resolves that once and reports it, instead of
/// leaving a row silently mute.
struct ShortcutLoadReport: Equatable, Sendable {
    /// Rows that lost an explicit override to another row and now use their own
    /// default.
    var revertedToDefault: [String] = []
    /// Rows left with no combination because their default was taken: the
    /// catalog shows them as needing a new one.
    var unregistered: Set<String> = []

    var isEmpty: Bool { revertedToDefault.isEmpty && unregistered.isEmpty }
    var changedCount: Int { revertedToDefault.count + unregistered.count }
}

/// The effective shortcut table: the defaults from `ShortcutDefinitions` plus
/// the user's overrides (T53 phase 2). Pure and value-typed, so the recorder,
/// the catalog, the menu and the tests all read the same thing.
struct ShortcutBindings: Equatable, Sendable {
    var overrides: [String: ShortcutOverride]

    init(overrides: [String: ShortcutOverride] = [:]) {
        self.overrides = overrides
    }

    static let defaults = ShortcutBindings()

    /// Default combination of every global row, built once from the table.
    static let defaultTable: [String: ShortcutBinding] = {
        var table: [String: ShortcutBinding] = [:]
        for definition in ShortcutDefinitions.all where definition.isGlobal {
            guard let key = definition.keyCode else { continue }
            table[definition.id] = ShortcutBinding(keyCode: key, modifiers: definition.modifiers)
        }
        return table
    }()

    /// The peek's hold key is registered on demand, outside the table, so no
    /// command may take it (T16/T53).
    static let reserved: [ShortcutBinding] = [
        ShortcutBinding(keyCode: kVK_ANSI_H, modifiers: ShortcutDefinitions.ctrlOpt),
    ]

    static let reservedReason = "⌃⌥H is held for the peek: press and hold it to look at the designated window."

    /// Combinations macOS keeps for itself (S02). The recorder refuses them
    /// with a reason instead of letting `RegisterEventHotKey` fail and leaving
    /// the row looking merely "blocked".
    ///
    /// Two of them are only taken when more than one input source is enabled,
    /// so this is a recording rule, not a load rule: a file that already holds
    /// one is left alone, because it may work on a Mac with a single source.
    static let systemCombinations: [ShortcutBinding: String] = [
        ShortcutBinding(keyCode: kVK_Tab, modifiers: cmdKey):
            "⌘⇥ switches apps: use another combination.",
        ShortcutBinding(keyCode: kVK_Escape, modifiers: optionKey | cmdKey):
            "⌥⌘Esc is Force Quit: use another combination.",
        ShortcutBinding(keyCode: kVK_UpArrow, modifiers: controlKey):
            "⌃↑ is Mission Control: use another combination.",
        ShortcutBinding(keyCode: kVK_Space, modifiers: controlKey):
            "⌃Space switches the input source when more than one is enabled: use another combination.",
        ShortcutBinding(keyCode: kVK_Space, modifiers: ShortcutDefinitions.ctrlOpt):
            "⌃⌥Space switches the input source when more than one is enabled: use another combination.",
    ]

    // MARK: - Reading

    func binding(for id: String) -> ShortcutBinding? {
        guard let definition = ShortcutDefinitions.definition(id: id), definition.isGlobal else {
            return nil
        }
        if let override = overrides[id] {
            return override.binding
        }
        return Self.defaultTable[id]
    }

    func isDisabled(_ id: String) -> Bool {
        overrides[id]?.isDisabled == true
    }

    func isModified(_ id: String) -> Bool {
        overrides[id] != nil
    }

    var modifiedCount: Int { overrides.count }

    /// What a row shows: the recorded combination, nothing when it is off, or
    /// the informational text of a row that has no key.
    func display(for id: String) -> String? {
        guard let definition = ShortcutDefinitions.definition(id: id) else { return nil }
        guard definition.isGlobal else { return definition.display }
        return binding(for: id)?.display
    }

    func display(forAction action: WindowController.ShortcutAction) -> String? {
        guard let definition = ShortcutDefinitions.all.first(where: {
            $0.action == action && $0.isGlobal
        }) else { return nil }
        return binding(for: definition.id)?.display
    }

    /// The row that already uses this combination, if any. Compared on the
    /// normalized mask, so a stray flag cannot hide a duplicate.
    func conflict(for binding: ShortcutBinding, excluding id: String) -> ShortcutDefinition? {
        let wanted = binding.normalized
        return ShortcutDefinitions.all.first { definition in
            definition.isGlobal && definition.id != id
                && self.binding(for: definition.id)?.normalized == wanted
        }
    }

    /// The default row may have been reassigned by another saved override.
    /// Restore must preserve the current table rather than create a duplicate.
    func restoreConflict(for id: String) -> ShortcutDefinition? {
        guard let wanted = Self.defaultTable[id] else { return nil }
        return conflict(for: wanted, excluding: id)
    }

    func validationError(for binding: ShortcutBinding, for id: String) -> ShortcutValidationError? {
        let wanted = binding.normalized
        // 0 is a real key (`kVK_ANSI_A`): only a negative code means no key.
        guard wanted.keyCode >= 0 else { return .noKey }
        if let reason = Self.systemCombinations[wanted] { return .systemCombination(reason) }
        guard wanted.hasGlobalModifier else { return .needsGlobalModifier }
        if Self.reserved.contains(wanted) { return .reserved(Self.reservedReason) }
        if let other = conflict(for: wanted, excluding: id) { return .conflict(other.title) }
        return nil
    }

    // MARK: - Editing

    /// Records a combination; one equal to the default simply removes the
    /// override, so *Restore Defaults* and "same as default" mean the same file.
    mutating func set(_ binding: ShortcutBinding?, for id: String) {
        guard let definition = ShortcutDefinitions.definition(id: id), definition.isGlobal else {
            return
        }
        guard let binding else {
            overrides[id] = nil
            return
        }
        let normalized = binding.normalized
        if normalized == Self.defaultTable[id] {
            overrides[id] = nil
        } else {
            overrides[id] = ShortcutOverride(binding: normalized)
        }
    }

    mutating func disable(_ id: String) {
        guard let definition = ShortcutDefinitions.definition(id: id), definition.isGlobal else {
            return
        }
        overrides[id] = ShortcutOverride(disabled: true)
    }

    mutating func restore(_ id: String) {
        overrides[id] = nil
    }

    mutating func restoreAll() {
        overrides.removeAll()
    }

    /// A file is never trusted to be well formed: unknown rows, invalid
    /// combinations and rows that only repeat the default are dropped here, so
    /// a hand-edited or older file cannot break the app (T53).
    static func sanitized(_ overrides: [String: ShortcutOverride]) -> [String: ShortcutOverride] {
        var result: [String: ShortcutOverride] = [:]
        for (id, override) in overrides {
            guard let definition = ShortcutDefinitions.definition(id: id), definition.isGlobal else {
                continue
            }
            if override.isDisabled {
                result[id] = ShortcutOverride(disabled: true)
                continue
            }
            guard let binding = override.binding,
                  binding.keyCode >= 0,
                  binding.hasGlobalModifier else { continue }
            let normalized = binding.normalized
            guard normalized != defaultTable[id] else { continue }
            result[id] = ShortcutOverride(binding: normalized)
        }
        return result
    }

    // MARK: - Conflicts (Q01)

    /// The table with the user's overrides applied and no two rows on the same
    /// combination.
    ///
    /// `sanitized(_:)` only drops rows that cannot work one at a time; this adds
    /// the rule that needs the whole table. Precedence: an explicit override
    /// wins over a default; a row that loses falls back to its own default when
    /// that is free, and otherwise keeps no combination and is reported, so the
    /// catalog can say why. Rows are visited by id, so a hand-edited file always
    /// resolves the same way.
    static func resolved(_ overrides: [String: ShortcutOverride])
        -> (bindings: ShortcutBindings, report: ShortcutLoadReport) {
        let accepted = sanitized(overrides)

        // 1. Claim combinations: explicit overrides first, then the defaults of
        //    the rows that have none. Every default is unique, so a default can
        //    only lose to an override.
        var owner: [ShortcutBinding: String] = [:]
        var granted: [String: ShortcutBinding] = [:]
        for id in accepted.keys.sorted() {
            guard let binding = accepted[id]?.binding?.normalized else { continue }
            // The peek's hold key is registered outside the table, so a file
            // must not take it, exactly as the recorder refuses it.
            guard Self.reserved.contains(binding) == false else { continue }
            if owner[binding] == nil {
                owner[binding] = id
                granted[id] = binding
            }
        }
        for (id, binding) in defaultTable.sorted(by: { $0.key < $1.key })
        where granted[id] == nil && accepted[id] == nil {
            if owner[binding] == nil {
                owner[binding] = id
                granted[id] = binding
            }
        }

        // 2. A row left without a combination tries its own default. A row the
        //    user turned off owns nothing and claims nothing back.
        var report = ShortcutLoadReport()
        for (id, own) in defaultTable.sorted(by: { $0.key < $1.key }) where granted[id] == nil {
            if accepted[id]?.isDisabled == true { continue }
            if accepted[id] != nil, owner[own] == nil {
                owner[own] = id
                granted[id] = own
                report.revertedToDefault.append(id)
            } else {
                report.unregistered.insert(id)
            }
        }

        // 3. Back to the file's shape: a row equal to its default stores nothing,
        //    and a row with no combination is stored as turned off, because the
        //    file has no other way to say "no key".
        var result: [String: ShortcutOverride] = [:]
        for (id, override) in accepted where override.isDisabled {
            result[id] = ShortcutOverride(disabled: true)
        }
        for (id, binding) in granted where binding != defaultTable[id] {
            result[id] = ShortcutOverride(binding: binding)
        }
        for id in report.unregistered {
            result[id] = ShortcutOverride(disabled: true)
        }
        return (ShortcutBindings(overrides: result), report)
    }
}
