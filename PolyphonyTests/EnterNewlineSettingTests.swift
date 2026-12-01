import XCTest
@testable import Polyphony

final class EnterNewlineSettingTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "net.wizard-limit.polyphony.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    func testDefaultIsOn() {
        let setting = EnterNewlineSetting(defaults: defaults)

        XCTAssertTrue(setting.isEnabled)
    }

    func testOffStateIsPersisted() {
        let setting = EnterNewlineSetting(defaults: defaults)
        setting.isEnabled = false

        let reloaded = EnterNewlineSetting(defaults: defaults)
        XCTAssertFalse(reloaded.isEnabled)
    }

    func testStoredOffStateIsLoaded() {
        defaults.set(false, forKey: EnterNewlineSetting.key)

        let setting = EnterNewlineSetting(defaults: defaults)
        XCTAssertFalse(setting.isEnabled)
    }
}
