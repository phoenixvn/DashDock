import XCTest

final class SharedDataStoreTests: XCTestCase {
    private var directory: URL!
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        suiteName = "DashDockTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func realtime(_ users: Int) -> CachedGA4Realtime {
        CachedGA4Realtime(activeUsers: users, topPages: [], timestamp: Date())
    }

    private func account(_ id: String, property: String?) -> GoogleAccount {
        var a = GoogleAccount(id: id, email: "\(id)@example.com", displayName: id, avatarURL: nil)
        a.ga4PropertyID = property
        return a
    }

    /// The widget runs in another process with its own UserDefaults; it must
    /// still see what the app wrote.
    func testMetricCacheIsReadableWithoutSharedDefaults() {
        let appStore = SharedDataStore(defaults: defaults, directory: directory)
        appStore.saveGA4Realtime(realtime(42))

        let widgetDefaults = UserDefaults(suiteName: suiteName + ".widget")!
        let widgetStore = SharedDataStore(defaults: widgetDefaults, directory: directory)
        XCTAssertEqual(widgetStore.loadGA4Realtime()?.activeUsers, 42)
        widgetDefaults.removePersistentDomain(forName: suiteName + ".widget")
    }

    func testLegacyDefaultsCacheIsStillRead() throws {
        defaults.set(try JSONEncoder().encode(realtime(7)), forKey: "ga4_realtime")
        let store = SharedDataStore(defaults: defaults, directory: directory)
        XCTAssertEqual(store.loadGA4Realtime()?.activeUsers, 7)
    }

    func testClaimingForAnotherAccountClearsCaches() {
        let store = SharedDataStore(defaults: defaults, directory: directory)
        XCTAssertTrue(store.claimMetricCaches(for: account("a", property: "1")))
        store.saveGA4Realtime(realtime(5))

        XCTAssertFalse(store.claimMetricCaches(for: account("a", property: "1")))
        XCTAssertNotNil(store.loadGA4Realtime())

        XCTAssertTrue(store.claimMetricCaches(for: account("a", property: "2")))
        XCTAssertNil(store.loadGA4Realtime())

        store.saveGA4Realtime(realtime(9))
        XCTAssertTrue(store.claimMetricCaches(for: account("b", property: "2")))
        XCTAssertNil(store.loadGA4Realtime())
    }

    func testTierIsMirroredForWidget() {
        let store = SharedDataStore(defaults: defaults, directory: directory)
        store.saveAppTier(.pro)

        let widgetDefaults = UserDefaults(suiteName: suiteName + ".widget")!
        let widgetStore = SharedDataStore(defaults: widgetDefaults, directory: directory)
        XCTAssertEqual(widgetStore.loadAppTier(), .pro)
        widgetDefaults.removePersistentDomain(forName: suiteName + ".widget")
    }
}
