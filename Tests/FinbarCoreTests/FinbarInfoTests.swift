#if canImport(XCTest)
import XCTest
@testable import FinbarCore

final class FinbarInfoTests: XCTestCase {
    func testVersionIsSemver() {
        let parts = FinbarInfo.version.split(separator: ".")
        XCTAssertEqual(parts.count, 3)
        XCTAssertTrue(parts.allSatisfy { Int($0) != nil })
    }
}
#endif
