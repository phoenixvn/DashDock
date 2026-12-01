import XCTest

final class RefreshPolicyTests: XCTestCase {
    func testIntervalNeverBelowPlanMinimum() {
        XCTAssertEqual(RefreshPolicy.effectiveInterval(requested: 15, minimum: 120), 120)
        XCTAssertEqual(RefreshPolicy.effectiveInterval(requested: 180, minimum: 120), 180)
        XCTAssertEqual(RefreshPolicy.effectiveInterval(requested: 30, minimum: 30), 30)
    }
}
