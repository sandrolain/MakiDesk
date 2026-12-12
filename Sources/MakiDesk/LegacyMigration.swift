import Foundation

/// One-time move from the app's previous name.
///
/// The bundle identifier and the Application Support folder both changed with
/// the rename, so without this the groups file would look missing and every
/// setting would go back to its default. The old material is moved, not copied:
/// the new location is only written when it does not exist yet, and a marker key
/// makes the migration run once.
enum LegacyMigration {
    /// The bundle identifier the app used before the rename.
    static let previousBundleID = "com.orbitdesk.app"
    static let previousFolder = "OrbitDesk"
    static let currentFolder = "MakiDesk"

    private static let marker = "migratedFromPreviousName"

    static func runIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: marker) else { return }
        migrateSettings(from: previousBundleID, to: defaults)
        if migrateFolder(from: previousFolder, to: currentFolder) {
            defaults.set(true, forKey: marker)
        }
    }

    /// Copies the old bundle's preferences into the current domain, leaving any
    /// key that is already set alone (so a migration can never overwrite a
    /// choice made after the rename).
    private static func migrateSettings(from bundleID: String, to defaults: UserDefaults) {
        guard let previous = defaults.persistentDomain(forName: bundleID) else { return }
        for (key, value) in previous where defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
        }
    }

    /// Moves `Application Support/<old>` to `Application Support/<new>` when the
    /// new folder does not exist yet. When both exist, the legacy contents are
    /// merged into the new folder without overwriting anything: items with the
    /// same name are left in the legacy folder and counted in the log, so their
    /// data is never lost. A failed move returns `false`, so the marker is not set.
    @discardableResult
    static func migrateFolder(from oldName: String, to newName: String, in base: URL? = nil) -> Bool {
        let fileManager = FileManager.default
        let root = base ?? fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        let old = root.appendingPathComponent(oldName, isDirectory: true)
        let new = root.appendingPathComponent(newName, isDirectory: true)
        guard fileManager.fileExists(atPath: old.path) else { return true }
        if fileManager.fileExists(atPath: new.path) {
            return mergeContents(of: old, into: new, fileManager: fileManager)
        }
        do {
            try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
            try fileManager.moveItem(at: old, to: new)
            return true
        } catch {
            MakiLog.store.error("migration: could not move the legacy folder")
            return false
        }
    }

    /// Moves every legacy item that has no counterpart in `destination`. Directories
    /// present on both sides are merged recursively. Returns `false` only when a
    /// move failed, so a retry on the next launch can finish the job.
    private static func mergeContents(of source: URL, into destination: URL, fileManager: FileManager) -> Bool {
        guard let items = try? fileManager.contentsOfDirectory(
            at: source, includingPropertiesForKeys: [.isDirectoryKey], options: []
        ) else {
            MakiLog.store.error("migration: could not list the legacy folder")
            return false
        }
        var complete = true
        var conflicts = 0
        for item in items {
            let target = destination.appendingPathComponent(item.lastPathComponent)
            let isDirectory = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard fileManager.fileExists(atPath: target.path) else {
                do { try fileManager.moveItem(at: item, to: target) } catch {
                    complete = false
                    MakiLog.store.error("migration: could not move a legacy item")
                }
                continue
            }
            var targetIsDirectory: ObjCBool = false
            if isDirectory, fileManager.fileExists(atPath: target.path, isDirectory: &targetIsDirectory),
               targetIsDirectory.boolValue {
                complete = mergeContents(of: item, into: target, fileManager: fileManager) && complete
                // Remove the legacy directory only once it is empty.
                if (try? fileManager.contentsOfDirectory(atPath: item.path))?.isEmpty == true {
                    try? fileManager.removeItem(at: item)
                }
            } else {
                conflicts += 1
            }
        }
        if conflicts > 0 {
            MakiLog.store.notice("migration: kept \(conflicts, privacy: .public) conflicting legacy item(s) in the old folder")
        }
        return complete
    }
}
