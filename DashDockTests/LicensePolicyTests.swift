import XCTest

final class LicensePolicyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 24 * 60 * 60

    func testTransientFailureKeepsProWithinGracePeriod() {
        let tier = LicensePolicy.tierAfterFailure(
            .transient, currentTier: .pro, lastValidatedAt: now - 3 * day, expiresAt: nil, now: now
        )
        XCTAssertEqual(tier, .pro)
    }

    func testTransientFailureDropsProAfterGracePeriod() {
        let tier = LicensePolicy.tierAfterFailure(
            .transient, currentTier: .pro, lastValidatedAt: now - 15 * day, expiresAt: nil, now: now
        )
        XCTAssertEqual(tier, .free)
    }

    func testTransientFailureDropsExpiredLicense() {
        let tier = LicensePolicy.tierAfterFailure(
            .transient, currentTier: .pro, lastValidatedAt: now - day, expiresAt: now - 1, now: now
        )
        XCTAssertEqual(tier, .free)
    }

    func testTransientFailureNeverUpgradesFree() {
        let tier = LicensePolicy.tierAfterFailure(
            .transient, currentTier: .free, lastValidatedAt: now, expiresAt: nil, now: now
        )
        XCTAssertEqual(tier, .free)
    }

    func testDefinitiveFailureDropsPro() {
        let tier = LicensePolicy.tierAfterFailure(
            .definitive, currentTier: .pro, lastValidatedAt: now, expiresAt: nil, now: now
        )
        XCTAssertEqual(tier, .free)
    }

    func testClassification() {
        XCTAssertEqual(LicensePolicy.classify(URLError(.notConnectedToInternet)), .transient)
        XCTAssertEqual(LicensePolicy.classify(PolarLicenseError.http(status: 503, message: "")), .transient)
        XCTAssertEqual(LicensePolicy.classify(PolarLicenseError.http(status: 429, message: "")), .transient)
        XCTAssertEqual(LicensePolicy.classify(PolarLicenseError.http(status: 404, message: "")), .definitive)
        XCTAssertEqual(LicensePolicy.classify(PolarLicenseError.invalidStatus("revoked")), .definitive)
        XCTAssertEqual(LicensePolicy.classify(PolarLicenseError.wrongBenefit), .definitive)
    }
}
