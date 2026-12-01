import Foundation

/// Decides the plan after a failed license check.
enum LicensePolicy {
    enum Failure {
        /// Network down, timeout, Polar 5xx/429, unreadable response: says nothing about the license.
        case transient
        /// Polar answered that the key is invalid, revoked, expired or for another product.
        case definitive
    }

    /// How long a Pro license keeps working without a successful check.
    static let offlineGracePeriod: TimeInterval = 14 * 24 * 60 * 60

    static func tierAfterFailure(
        _ failure: Failure,
        currentTier: AppTier,
        lastValidatedAt: Date?,
        expiresAt: Date?,
        now: Date = Date()
    ) -> AppTier {
        guard failure == .transient, currentTier == .pro, let lastValidatedAt else { return .free }
        if let expiresAt, expiresAt <= now { return .free }
        return now.timeIntervalSince(lastValidatedAt) <= offlineGracePeriod ? .pro : .free
    }

    static func classify(_ error: Error) -> Failure {
        switch error {
        case is URLError, is DecodingError:
            return .transient
        case let polar as PolarLicenseError:
            switch polar {
            case .http(let status, _):
                return (status >= 500 || status == 429) ? .transient : .definitive
            case .invalidResponse, .invalidConfiguration:
                return .transient
            case .invalidStatus, .wrongBenefit:
                return .definitive
            }
        default:
            return .transient
        }
    }
}
