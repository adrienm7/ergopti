// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportObserverLockTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Observer Lock Tests
// DESCRIPTION:
// Whoever stops a look, and the look that asks whether it was stopped, take turns.
// The test holds the turn itself: neither may go on before it is given back.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportObserverLockTests: XCTestCase {
	private typealias Scene = VHIDReportObserverScene
	private typealias Observer = OwnedVirtualHIDDaemonReportObserver
	/// The longest that a call which does not wait for its turn may take to be noticed.
	private static let notice = 0.5

	/// Makes the call on another thread while the test holds the turn; the call must end only afterwards.
	private func assertWaitsForItsTurn(_ observer: Observer, _ call: @escaping () -> Void) throws {
		let state = try XCTUnwrap(Mirror(reflecting: observer).children.first { $0.label == "state" }?.value as? NSLock)
		let ended = DispatchSemaphore(value: 0)
		state.lock()
		Thread.detachNewThread { call(); ended.signal() }
		let early = ended.wait(timeout: .now() + Self.notice)
		state.unlock()
		XCTAssertEqual(early, .timedOut, "it did not wait for its turn")
		if early == .timedOut { ended.wait() }
	}

	func testAStopWaitsForItsTurnAndIsHeard() throws {
		let fixture = try VHIDReportFixture()
		defer { XCTAssertNoThrow(try fixture.remove()) }
		let observer = try offMainThread { [system = fixture.system] in Observer.acquire(in: system) }
		try assertWaitsForItsTurn(observer) { observer.stop() }
		XCTAssertEqual(try offMainThread { Scene.word(observer.observe()) }, "unavailable stopped")
	}

	func testALookWaitsForItsTurnToAskWhetherItWasStopped() throws {
		let fixture = try VHIDReportFixture()
		defer { XCTAssertNoThrow(try fixture.remove()) }
		let observer = try offMainThread { [system = fixture.system] in Observer.acquire(in: system) }
		var word = ""
		try assertWaitsForItsTurn(observer) { word = Scene.word(observer.observe()) }
		XCTAssertEqual(word, "unavailable endpoint", "nobody stopped it: there is only no daemon")
	}
}
#endif
