import XCTest
@testable import MakiShared

final class MakiDesignTests: XCTestCase {
    func testIsDarkFromHex() {
        XCTAssertEqual(MakiDesign.isDark(hex: "#000000"), true)
        XCTAssertEqual(MakiDesign.isDark(hex: "#FFFFFF"), false)
        XCTAssertEqual(MakiDesign.isDark(hex: "#1E1E2E"), true)
        XCTAssertNil(MakiDesign.isDark(hex: "red"))
    }

    func testRadiiMatchTheMainAppScale() {
        XCTAssertEqual(MakiDesign.Radius.row, 8)
        XCTAssertEqual(MakiDesign.Radius.card, 12)
    }
}
