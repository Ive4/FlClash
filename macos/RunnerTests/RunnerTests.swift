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

  func testSRGBFlutterDartProjectResolvesICUDataPath() {
    let project = SRGBFlutterDartProject()
    let selector = NSSelectorFromString("ICUDataPath")
    XCTAssertTrue(project.responds(to: selector))
    typealias ICUDataPathIMP = @convention(c) (AnyObject, Selector) -> NSString?
    let imp = project.method(for: selector)
    let fn = unsafeBitCast(imp, to: ICUDataPathIMP.self)
    let path = fn(project, selector) as String?
    XCTAssertNotNil(path)
    XCTAssertTrue(path?.hasSuffix("/icudtl.dat") == true)
    if let path {
      XCTAssertTrue(FileManager.default.fileExists(atPath: path))
    }
  }
}
