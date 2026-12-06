import XCTest
@testable import MakiHomebrewCore

final class HomebrewAnalysisTests: XCTestCase {
    func testLeafUnusedCandidatesAreScoredByAge() {
        let now = Date(timeIntervalSince1970: 2_000_000)
        let old = HomebrewFormula(
            name: "old-tool",
            fullName: "old-tool",
            description: "Old",
            installedVersions: ["1.0"],
            installedOnRequest: true,
            pinned: false,
            outdated: false,
            caveat: nil,
            lastUsedAt: Date(timeIntervalSince1970: 1_000_000),
            usageConfidence: .measured,
            isLeaf: true
        )
        let recent = HomebrewFormula(
            name: "recent-tool",
            fullName: "recent-tool",
            description: "Recent",
            installedVersions: ["1.0"],
            installedOnRequest: true,
            pinned: false,
            outdated: false,
            caveat: nil,
            lastUsedAt: now,
            usageConfidence: .measured,
            isLeaf: true
        )

        let candidates = HomebrewAnalysis.candidates(
            HomebrewInventory(formulas: [recent, old]),
            now: now
        )

        XCTAssertEqual(candidates.count, 2)
        XCTAssertEqual(candidates.first?.formula.name, "old-tool")
    }

    func testDependenciesAreExcludedFromUnusedCandidates() {
        let formula = HomebrewFormula(
            name: "dependency",
            fullName: "dependency",
            description: "",
            installedVersions: ["1"],
            installedOnRequest: false,
            pinned: false,
            outdated: false,
            caveat: nil,
            isLeaf: false
        )
        let candidates = HomebrewAnalysis.candidates(
            HomebrewInventory(formulas: [formula])
        )
        XCTAssertTrue(candidates.isEmpty)
    }
}
