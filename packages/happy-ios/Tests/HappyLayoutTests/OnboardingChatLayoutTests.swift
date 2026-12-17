import HappyLayout
import XCTest

final class OnboardingChatLayoutTests: XCTestCase {
    func testInlineControlsFitTheTranscriptAndItsContentLimit() {
        let sizes = [CGSize(width: 410, height: 36.2), CGSize(width: 170, height: 50)]
        let small = OnboardingChatLayout(width: 300, maxContentWidth: 600, sizes: sizes)
        XCTAssertEqual(small.frames, [CGRect(x: 16, y: 8, width: 268, height: 37), CGRect(x: 16, y: 53, width: 268, height: 50)])
        XCTAssertEqual(small.height, 103)
        let wide = OnboardingChatLayout(width: 1024, maxContentWidth: 400, sizes: sizes)
        XCTAssertEqual(wide.frames, [CGRect(x: 328, y: 8, width: 368, height: 37), CGRect(x: 372, y: 53, width: 280, height: 50)])
        XCTAssertEqual(OnboardingChatLayout(width: 320, maxContentWidth: 600, sizes: []).height, 0)
    }
}
