import XCTest
@testable import RemindersAtMac

final class SmokeTests: XCTestCase {
    func testBundleIdentifier() {
        XCTAssertEqual(Bundle(for: AppDelegate.self).bundleIdentifier, "com.kabatash.RemindersAtMac")
    }
}
