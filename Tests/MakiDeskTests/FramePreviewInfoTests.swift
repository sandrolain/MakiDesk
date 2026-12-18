import XCTest
@testable import MakiDesk

final class FramePreviewInfoTests: XCTestCase {
    func testProportionLabelRecognizesHalfAndCommonAxisFractions() {
        XCTAssertEqual(FramePreviewInfo.proportionLabel(share: CGSize(width: 0.5, height: 1)), "1/2")
        XCTAssertEqual(FramePreviewInfo.proportionLabel(share: CGSize(width: 1.0 / 3.0, height: 1)), "1/3")
        XCTAssertEqual(FramePreviewInfo.proportionLabel(share: CGSize(width: 2.0 / 3.0, height: 1)), "2/3")
    }

    func testProportionLabelRecognizesQuarter() {
        XCTAssertEqual(FramePreviewInfo.proportionLabel(share: CGSize(width: 0.5, height: 0.5)), "1/4")
    }

    func testProportionLabelRecognizesFullAndGolden() {
        XCTAssertEqual(FramePreviewInfo.proportionLabel(share: CGSize(width: 1, height: 1)), "Full")
        XCTAssertEqual(FramePreviewInfo.proportionLabel(share: CGSize(width: 0.618, height: 0.618)), "Golden φ")
    }

    func testProportionLabelUsesPercentagesForArbitraryShares() {
        XCTAssertEqual(FramePreviewInfo.proportionLabel(share: CGSize(width: 0.47, height: 0.86)), "47% × 86%")
    }
}
