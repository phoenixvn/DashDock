import Foundation

enum RefreshPolicy {
    static let minimumReportInterval: TimeInterval = 60

    /// The interval actually used for polling: never below the plan's minimum.
    static func effectiveInterval(requested: TimeInterval, minimum: TimeInterval) -> TimeInterval {
        max(requested, minimum)
    }
}
