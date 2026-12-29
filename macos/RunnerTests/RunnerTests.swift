import Cocoa
import FlutterMacOS
import XCTest
@testable import FlClash

class RunnerTests: XCTestCase {
  func testSRGBFlutterDartProjectDisablesWideGamut() {
    let project = SRGBFlutterDartProject()
    let selector = NSSelectorFromString("enableWideGamut")
    XCTAssertTrue(project.responds(to: selector))
    typealias EnableWideGamutIMP = @convention(c) (AnyObject, Selector) -> ObjCBool
    let imp = project.method(for: selector)
    let fn = unsafeBitCast(imp, to: EnableWideGamutIMP.self)
    XCTAssertFalse(fn(project, selector).boolValue)
  }
}
