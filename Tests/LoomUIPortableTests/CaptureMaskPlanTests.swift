import Foundation
@testable import LoomUI
import XCTest

final class CaptureMaskPlanTests: XCTestCase {
    func testAMaskIsMadeOnlyWhenNoneIsThereComingOrSpare() {
        XCTAssertEqual(LoomCaptureMaskStep.next(hasMask: true, isPending: true, hasSpare: true, isAvailable: true), .place)
        XCTAssertEqual(LoomCaptureMaskStep.next(hasMask: false, isPending: true, hasSpare: true, isAvailable: true), .wait)
        XCTAssertEqual(LoomCaptureMaskStep.next(hasMask: false, isPending: false, hasSpare: true, isAvailable: true), .reuse)
        XCTAssertEqual(LoomCaptureMaskStep.next(hasMask: false, isPending: false, hasSpare: false, isAvailable: true), .request)
        XCTAssertEqual(LoomCaptureMaskStep.next(hasMask: false, isPending: false, hasSpare: false, isAvailable: false), .none)
    }

    func testAvailabilityIsAskedLast() {
        var asked = 0
        func available() -> Bool { asked += 1; return true }
        _ = LoomCaptureMaskStep.next(hasMask: true, isPending: false, hasSpare: false, isAvailable: available())
        _ = LoomCaptureMaskStep.next(hasMask: false, isPending: true, hasSpare: false, isAvailable: available())
        _ = LoomCaptureMaskStep.next(hasMask: false, isPending: false, hasSpare: true, isAvailable: available())
        XCTAssertEqual(asked, 0)
        _ = LoomCaptureMaskStep.next(hasMask: false, isPending: false, hasSpare: false, isAvailable: available())
        XCTAssertEqual(asked, 1)
    }

    func testAnAnimatedLayerIsCoveredAtBothSizes() {
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 40)
        let still = LoomCaptureMaskPlacement(bounds: bounds, shown: nil)
        XCTAssertEqual(still.frame, bounds)
        XCTAssertEqual(still.content, bounds)
        let moving = LoomCaptureMaskPlacement(bounds: bounds, shown: CGRect(x: -20, y: -10, width: 80, height: 90))
        XCTAssertEqual(moving.frame, CGRect(x: -20, y: -10, width: 120, height: 90))
        XCTAssertEqual(moving.content, CGRect(x: 20, y: 10, width: 100, height: 40))
    }

    func testAnotherMaskSitsWithinTheCaptureMask() {
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 40)
        XCTAssertEqual(LoomCaptureMaskPlacement.nested(in: bounds, host: nil), bounds)
        XCTAssertEqual(LoomCaptureMaskPlacement.nested(in: bounds, host: CGRect(x: -20, y: -10, width: 120, height: 90)),
                       CGRect(x: 20, y: 10, width: 100, height: 40))
    }
}
