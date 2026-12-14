// Minimal XCTest stand-in so tests run with only the Command Line Tools (no Xcode).
import Foundation
import ObjectiveC

var failures = 0
var currentTest = ""

func fail(_ msg: String, _ file: StaticString, _ line: UInt) {
    failures += 1
    print("  ✗ \(currentTest) \(file):\(line) \(msg)")
}

func XCTAssertTrue(_ v: @autoclosure () -> Bool, _ m: String = "", file: StaticString = #filePath, line: UInt = #line) {
    if !v() { fail("expected true \(m)", file, line) }
}
func XCTAssertFalse(_ v: @autoclosure () -> Bool, _ m: String = "", file: StaticString = #filePath, line: UInt = #line) {
    if v() { fail("expected false \(m)", file, line) }
}
func XCTAssertNil<T>(_ v: @autoclosure () -> T?, _ m: String = "", file: StaticString = #filePath, line: UInt = #line) {
    if let x = v() { fail("expected nil, got \(x) \(m)", file, line) }
}
func XCTAssertNotNil<T>(_ v: @autoclosure () -> T?, _ m: String = "", file: StaticString = #filePath, line: UInt = #line) {
    if v() == nil { fail("expected non-nil \(m)", file, line) }
}
func XCTAssertEqual<T: Equatable>(_ a: @autoclosure () -> T, _ b: @autoclosure () -> T, _ m: String = "",
                                  file: StaticString = #filePath, line: UInt = #line) {
    let x = a(), y = b()
    if x != y { fail("\(x) != \(y) \(m)", file, line) }
}
func XCTAssertGreaterThan<T: Comparable>(_ a: T, _ b: T, _ m: String = "", file: StaticString = #filePath, line: UInt = #line) {
    if !(a > b) { fail("\(a) !> \(b) \(m)", file, line) }
}
func XCTAssertLessThanOrEqual<T: Comparable>(_ a: T, _ b: T, _ m: String = "", file: StaticString = #filePath, line: UInt = #line) {
    if !(a <= b) { fail("\(a) !<= \(b) \(m)", file, line) }
}

@objcMembers class XCTestCase: NSObject {
    required override init() {}
}

var ran = 0
for cls in [RuleMatcherTests.self, BannerParserTests.self, ToneSynthTests.self, OnlineSoundsTests.self] as [XCTestCase.Type] {
    var count: UInt32 = 0
    guard let methods = class_copyMethodList(cls, &count) else { continue }
    for i in 0..<Int(count) {
        let sel = method_getName(methods[i])
        let name = NSStringFromSelector(sel)
        guard name.hasPrefix("test") else { continue }
        currentTest = "\(cls).\(name)"
        let before = failures
        _ = cls.init().perform(sel)
        ran += 1
        print(failures == before ? "  ✓ \(currentTest)" : "")
    }
    free(methods)
}
print("\(ran) tests, \(failures) failures")
exit(failures == 0 ? 0 : 1)
