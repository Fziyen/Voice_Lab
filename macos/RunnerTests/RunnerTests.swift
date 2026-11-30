import Cocoa
import FlutterMacOS
import XCTest

class RunnerTests: XCTestCase {
  func testBundleIdentifier() {
    XCTAssertEqual(Bundle.main.bundleIdentifier, "app.voicelab.trainer")
  }
}
