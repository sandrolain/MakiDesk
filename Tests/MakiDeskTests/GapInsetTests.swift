import XCTest
import AppKit
@testable import MakiDesk

@MainActor
final class GapInsetTests: XCTestCase {
    func testEvenGapInsetsEachSideByHalf() {
        let frame = TilingEngine.gapInset(CGRect(x: 0, y: 0, width: 1000, height: 600), gap: 10)
        XCTAssertEqual(frame, CGRect(x: 5, y: 5, width: 990, height: 590))
    }

    func testOddGapNeverOverlapsNeighbour() {
        // Two halves sharing the edge at x = 500 with a 5 pt gap (2.5 pt per side).
        let left = TilingEngine.gapInset(CGRect(x: 0, y: 0, width: 500, height: 600), gap: 5)
        let right = TilingEngine.gapInset(CGRect(x: 500, y: 0, width: 500, height: 600), gap: 5)
        XCTAssertLessThanOrEqual(left.maxX, right.minX)
        XCTAssertEqual(left.maxX, 497)
        XCTAssertEqual(right.minX, 503)
    }

    func testResultIsWholePoints() {
        let frame = TilingEngine.gapInset(CGRect(x: 0.4, y: 0.4, width: 333.3, height: 200.2), gap: 7)
        XCTAssertEqual(frame, frame.integral)
    }

    func testZeroGapKeepsSlotExactly() {
        let slot = CGRect(x: 12, y: 30, width: 400, height: 300)
        XCTAssertEqual(TilingEngine.gapInset(slot, gap: 0), slot)
    }
}
