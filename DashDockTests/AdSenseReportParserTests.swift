import XCTest

final class AdSenseReportParserTests: XCTestCase {
    private func decode(_ json: String) throws -> AdSenseReportResponse {
        try JSONDecoder().decode(AdSenseReportResponse.self, from: Data(json.utf8))
    }

    func testTotalsMatchByHeaderName() throws {
        let report = try decode("""
        {"headers":[{"name":"CLICKS"},{"name":"ESTIMATED_EARNINGS"},{"name":"IMPRESSIONS"},
                    {"name":"PAGE_VIEWS_RPM"},{"name":"COST_PER_CLICK"}],
         "totals":{"cells":[{"value":"12"},{"value":"3.45"},{"value":"900"},{"value":"1.5"},{"value":"0.29"}]}}
        """)
        let totals = AdSenseReportParser.totals(report)
        XCTAssertEqual(totals, .init(earnings: 3.45, clicks: 12, impressions: 900, rpm: 1.5, cpc: 0.29))
    }

    func testEarningsUsesEarningsColumn() throws {
        let report = try decode("""
        {"headers":[{"name":"CLICKS"},{"name":"ESTIMATED_EARNINGS"}],
         "totals":{"cells":[{"value":"12"},{"value":"7.5"}]}}
        """)
        XCTAssertEqual(AdSenseReportParser.earnings(report), 7.5)
    }

    func testDailyEarnings() throws {
        let report = try decode("""
        {"headers":[{"name":"DATE"},{"name":"ESTIMATED_EARNINGS"}],
         "rows":[{"cells":[{"value":"2026-04-20"},{"value":"1.25"}]},
                 {"cells":[{"value":"2026-04-21"},{"value":"2.5"}]}]}
        """)
        let daily = AdSenseReportParser.dailyEarnings(report)
        XCTAssertEqual(daily.map(\.date), ["2026-04-20", "2026-04-21"])
        XCTAssertEqual(daily.map(\.earnings), [1.25, 2.5])
    }

    func testEmptyReport() throws {
        let report = try decode("{}")
        XCTAssertEqual(AdSenseReportParser.totals(report), .init())
        XCTAssertEqual(AdSenseReportParser.earnings(report), 0)
        XCTAssertTrue(AdSenseReportParser.dailyEarnings(report).isEmpty)
    }
}
