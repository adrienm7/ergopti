// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/TestWaits.swift

// ==============================================================================
// MODULE: Test Waits
// DESCRIPTION:
// No test waits for ever. A step that never came kept the whole program waiting
// on a Mac, and every test after it was lost with its answer. In this module
// `wait()` therefore ends by itself: the test that waited for nothing fails, and
// goes on to its own end.
// ==============================================================================

import Dispatch
import XCTest

/// The longest wait of a test in seconds: far more than any step takes, on a busy computer too.
let kLongestTestWait: TimeInterval = 30

enum TestWaits {
	/// How long `wait()` waits and what it does then: only the test of the wait itself changes them.
	static var limit = kLongestTestWait
	static var report: (String) -> Void = { XCTFail($0) }
}
// The signatures are exactly the system's, so that these are the ones every test of this module calls.
extension DispatchSemaphore {
	/// Stands in for the endless wait of the system.
	func wait() { if wait(timeout: .now() + TestWaits.limit) == .timedOut { TestWaits.report("nobody gave the signal this waits for") } }
}
extension DispatchGroup {
	/// Stands in for the endless wait of the system.
	func wait() { if wait(timeout: .now() + TestWaits.limit) == .timedOut { TestWaits.report("the work this waits for never ended") } }
}

final class TestWaitsTests: XCTestCase {
	func testAWaitForNothingEndsAndIsReported() {
		let former = (TestWaits.limit, TestWaits.report)
		defer { (TestWaits.limit, TestWaits.report) = former }
		var said: [String] = []
		TestWaits.limit = 0
		TestWaits.report = { said.append($0) }
		let signal = DispatchSemaphore(value: 0), work = DispatchGroup()
		signal.wait()
		work.enter(); work.wait(); work.leave()
		XCTAssertEqual(said.count, 2)
		signal.signal(); signal.wait(); work.wait()
		XCTAssertEqual(said.count, 2, "what came is not reported")
	}
}
