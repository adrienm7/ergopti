// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportMainWatchTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Main Watch Tests
// DESCRIPTION:
// The tests of a request watch its flags while its own thread works. A mirror
// copies each part declared before the one that is asked for: a list or an owner
// copied while it is replaced is freed twice, and the test program dies later.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportMainWatchTests: XCTestCase {
	private var desk: VHIDReportMainDesk!
	private var before: Set<Int32> = []
	override func setUpWithError() throws { before = openDescriptors(); desk = try VHIDReportMainDesk() }
	override func tearDownWithError() throws { try desk.remove(); desk = nil; VHIDReportFixture.close(since: before) }

	func testNothingThatIsReplacedComesBeforeAFlagTheTestsWatch() throws {
		try desk.acquire()
		let parts = Array(Mirror(reflecting: desk.operation!).children)
		// Set once for all when the owner is made.
		let kept: Set<String> = ["lock", "sourceLock", "creator", "system"]
		for flag in ["scriptFinished", "refused", "cancelled", "sourceAttempted"] {
			let place = try XCTUnwrap(parts.firstIndex { $0.label == flag }, flag)
			for part in parts[..<place] where !kept.contains(part.label ?? "") {
				XCTAssertTrue(part.value is Bool || part.value is Int || part.value is VHIDReportMainDesk.Operation.Result, "\(part.label ?? "") comes before \(flag)")
			}
		}
		XCTAssertTrue(desk.retire())
	}
}
#endif
