import XCTest
import AppKit
@testable import MakiDesk

@MainActor
final class LadderMinimumTests: XCTestCase {
    private let area = CGRect(x: 0, y: 0, width: 1000, height: 600)

    /// An app whose minimum width (600 of 1000) lies between the half and the
    /// major golden states: start-minor, start-half and start-major collapse
    /// onto the first two, so a plain step would stay put.
    private func statesWithWidthFloor() -> [CGRect] {
        TilingEngine.ladderRects(area: area, axis: .horizontal, orthogonal: 0...600,
                                 minimum: CGSize(width: 600, height: 0))
    }

    func testStepSkipsStatesCollapsedByMinimum() {
        let states = statesWithWidthFloor()
        XCTAssertEqual(states[0], states[1])
        let slot = TilingEngine.LadderSlot.step(0)
        XCTAssertEqual(TilingEngine.advancing(slot, by: 1, states: states), .step(2))
    }

    func testStepBackOverCollapsedStatesReachesStart() {
        let states = statesWithWidthFloor()
        XCTAssertEqual(TilingEngine.advancing(.step(2), by: -1, states: states), .step(1))
        XCTAssertEqual(TilingEngine.advancing(.step(1), by: -1, states: states), .beforeStart)
    }

    func testUnaffectedStepIsPlain() {
        let states = TilingEngine.ladderRects(area: area, axis: .horizontal, orthogonal: 0...600)
        XCTAssertEqual(TilingEngine.advancing(.step(3), by: 1, states: states), .step(4))
        XCTAssertEqual(TilingEngine.advancing(.step(6), by: 1, states: states), .afterEnd)
        XCTAssertEqual(TilingEngine.advancing(.beforeStart, by: 1, states: states), .step(0))
    }
}
