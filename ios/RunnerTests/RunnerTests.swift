import Flutter
import UIKit
import XCTest

class RunnerTests: XCTestCase {
  func testBundleIdentifier() {
    XCTAssertEqual(Bundle.main.bundleIdentifier, "app.voicelab.trainer")
  }
}
