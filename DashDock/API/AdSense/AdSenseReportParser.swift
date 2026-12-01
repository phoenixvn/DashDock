import Foundation

/// Turns AdSense report responses into the values cached for the UI.
/// Cells are matched by header name, so metric order in the request doesn't matter.
enum AdSenseReportParser {
    struct Totals: Equatable {
        var earnings = 0.0
        var clicks = 0
        var impressions = 0
        var rpm = 0.0
        var cpc = 0.0
    }

    static func totals(_ report: AdSenseReportResponse) -> Totals {
        let headers = report.headers ?? []
        let cells = report.totals?.cells ?? []
        var result = Totals()

        for (i, header) in headers.enumerated() where i < cells.count {
            let val = cells[i].value ?? "0"
            switch header.name {
            case "ESTIMATED_EARNINGS": result.earnings = Double(val) ?? 0
            case "CLICKS": result.clicks = Int(val) ?? 0
            case "IMPRESSIONS": result.impressions = Int(val) ?? 0
            case "PAGE_VIEWS_RPM": result.rpm = Double(val) ?? 0
            case "COST_PER_CLICK": result.cpc = Double(val) ?? 0
            default: break
            }
        }
        return result
    }

    static func earnings(_ report: AdSenseReportResponse) -> Double {
        let cells = report.totals?.cells ?? []
        let idx = report.headers?.firstIndex { $0.name == "ESTIMATED_EARNINGS" } ?? 0
        guard idx < cells.count else { return 0 }
        return Double(cells[idx].value ?? "0") ?? 0
    }

    static func dailyEarnings(_ report: AdSenseReportResponse) -> [CachedAdSenseRevenue.DailyEarning] {
        let headers = report.headers ?? []
        let rows = report.rows ?? []

        let dateIdx = headers.firstIndex { $0.name == "DATE" } ?? 0
        let earningsIdx = headers.firstIndex { $0.name == "ESTIMATED_EARNINGS" } ?? 1

        return rows.compactMap { row in
            guard dateIdx < row.cells.count, earningsIdx < row.cells.count else { return nil }
            let date = row.cells[dateIdx].value ?? ""
            let earnings = Double(row.cells[earningsIdx].value ?? "0") ?? 0
            return CachedAdSenseRevenue.DailyEarning(date: date, earnings: earnings)
        }
    }
}
