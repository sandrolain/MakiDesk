import XCTest
@testable import MakiDesk

/// The compact switcher is centred on its screen's visible frame, whatever
/// the mini-map does: an earlier rule pushed it to the screen edge whenever the
/// default top-right map overlapped it, which read as the panel sitting too low.
@MainActor
final class PaletteCompactOriginTests: XCTestCase {
    func testCentredOnAScreenWithAZeroOrigin() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = WindowPalette.compactOrigin(screen: screen, size: CGSize(width: 900, height: 600))
        XCTAssertEqual(origin, CGPoint(x: 270, y: 150))
    }

    func testCentredOnASecondaryDisplayWithNegativeCoordinates() {
        // A display to the left of the main one has negative global x.
        let screen = CGRect(x: -1920, y: 40, width: 1920, height: 1040)
        let origin = WindowPalette.compactOrigin(screen: screen, size: CGSize(width: 800, height: 500))
        XCTAssertEqual(origin, CGPoint(x: -1360, y: 310))
    }
}
