import XCTest
@testable import MakiDesk

final class LegacyMigrationTests: XCTestCase {
    func testFolderMigrationMovesLegacyDataAndIsIdempotent() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MakiDeskMigration-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let old = root.appendingPathComponent("OrbitDesk", isDirectory: true)
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try Data("settings".utf8).write(to: old.appendingPathComponent("settings.json"))

        XCTAssertTrue(LegacyMigration.migrateFolder(from: "OrbitDesk", to: "MakiDesk", in: root))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("MakiDesk/settings.json").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        XCTAssertTrue(LegacyMigration.migrateFolder(from: "OrbitDesk", to: "MakiDesk", in: root))
    }

    func testBothFoldersExistMergesWithoutOverwriting() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MakiDeskMigration-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let fileManager = FileManager.default
        let old = root.appendingPathComponent("OrbitDesk", isDirectory: true)
        let new = root.appendingPathComponent("MakiDesk", isDirectory: true)
        try fileManager.createDirectory(at: old.appendingPathComponent("Note"), withIntermediateDirectories: true)
        try fileManager.createDirectory(at: new.appendingPathComponent("Note"), withIntermediateDirectories: true)
        try Data("legacy notes".utf8).write(to: old.appendingPathComponent("Note/note-a.txt"))
        try Data("legacy groups".utf8).write(to: old.appendingPathComponent("groups.json"))
        try Data("legacy settings".utf8).write(to: old.appendingPathComponent("settings.json"))
        try Data("newer settings".utf8).write(to: new.appendingPathComponent("settings.json"))

        XCTAssertTrue(LegacyMigration.migrateFolder(from: "OrbitDesk", to: "MakiDesk", in: root))

        XCTAssertEqual(try String(contentsOf: new.appendingPathComponent("groups.json"), encoding: .utf8), "legacy groups")
        XCTAssertEqual(try String(contentsOf: new.appendingPathComponent("Note/note-a.txt"), encoding: .utf8), "legacy notes")
        XCTAssertEqual(try String(contentsOf: new.appendingPathComponent("settings.json"), encoding: .utf8), "newer settings")
        XCTAssertEqual(try String(contentsOf: old.appendingPathComponent("settings.json"), encoding: .utf8), "legacy settings")
    }
}
