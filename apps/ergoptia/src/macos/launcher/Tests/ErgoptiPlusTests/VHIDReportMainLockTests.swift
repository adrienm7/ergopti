// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportMainLockTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Main Lock Tests
// DESCRIPTION:
// The request is prepared on one thread while others may ask about it or stop it.
// Here another thread holds the request's lock at one moment of the preparation:
// the preparation changes nothing and goes no further until the lock is free, then
// ends as it should.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportMainLockTests: XCTestCase {
	private typealias Desk = VHIDReportMainDesk
	private typealias Gate = VHIDReportMainGate
	/// Another thread, which takes a lock when it is told to and keeps it until it is told to give it back.
	private final class Holder {
		private let state = NSLock(), leave = DispatchSemaphore(value: 0)
		private var taken = false
		var holds: Bool { state.withLock { taken } }
		/// Returns once the lock is held; only the first call does something.
		func take(_ lock: NSRecursiveLock?) {
			guard let lock, !holds else { return }
			let ready = DispatchSemaphore(value: 0)
			Thread.detachNewThread { [leave] in
				lock.lock(); ready.signal()
				leave.wait()
				lock.unlock()
			}
			ready.wait()
			state.withLock { taken = true }
		}
		func release() { leave.signal() }
	}
	private var desk: VHIDReportMainDesk!, holder: Holder!
	private var before: Set<Int32> = []

	override func setUpWithError() throws {
		before = openDescriptors(); desk = try Desk(); holder = Holder()
		desk.fixture.prompted = { _ in [NSAppleScript.errorNumber: -128] }
	}
	override func tearDownWithError() throws {
		holder?.release(); holder = nil
		Gate.release()
		try desk?.remove(); desk = nil
		VHIDReportFixture.close(since: before)
	}
	private func part<T>(_ name: String) -> T? { Desk.part(desk.operation!, name) }
	private func hold() { holder.take(part("lock")) }
	private func start() throws { XCTAssertTrue(try offMainThread { [desk] in desk!.operation.start() }) }

	/// Starts the request, whose lock is taken on its way.
	/// - Parameter wentOn: Whether the preparation did what comes next.
	private func assertWaits(_ wentOn: () -> Bool, thenIs result: String, line: UInt = #line) throws {
		try start()
		LeaseGuardianFixture.until("the lock is held") { holder.holds || part("scriptFinished") == true }
		XCTAssertTrue(holder.holds, "the lock was never taken", line: line)
		for _ in 0..<300 where !wentOn() { usleep(LauncherTimings.testFastPoll.microseconds) }
		XCTAssertFalse(wentOn(), "it went on without the lock", line: line)
		holder.release()
		LeaseGuardianFixture.until("it ends") { part("scriptFinished") == true }
		XCTAssertEqual(try desk.poll(), result, line: line)
	}

	func testALostLauncherIsNotedInItsTurn() throws {
		try desk.acquire()
		// The first look is the one of the start itself.
		desk.look = Desk.at(2) { [unowned self] in desk.fixture.users = (0, 0); hold() }
		try assertWaits({ part("refused") == true }, thenIs: "unavailable")
	}

	func testARefusalIsNotedInItsTurn() throws {
		desk.fixture.system.helper = { .failure(.downloadAbsent) }
		desk.fixture.system.request.log = { [unowned self] _ in hold() }
		try desk.acquire()
		try assertWaits({ part("refused") == true }, thenIs: "unavailable")
	}

	func testTheHelperIsOpenedInItsTurn() throws {
		let helper = desk.fixture.system.helper
		desk.fixture.system.helper = { [unowned self] in hold(); return helper() }
		try desk.acquire()
		try assertWaits({ part("sourceAttempted") == true }, thenIs: "cancelled")
	}

	func testTheHelpersCodeIsAskedAboutInItsTurn() throws {
		let helper = desk.fixture.system.helper, code = desk.fixture.system.request.code
		var stands = true, asked = false
		desk.fixture.system.helper = { [unowned self] in
			stands = Gate.answerThisThread { [unowned self] question in
				// Between the moment the launcher says that it opens the helper and the moment it has it.
				if question.call == .open, part("sourceAttempted") == true { hold() }
				return .goOn
			}
			return helper()
		}
		desk.fixture.system.request.code = { asked = true; return code($0, $1) }
		try desk.acquire()
		try start()
		LeaseGuardianFixture.until("the lock is held") { holder.holds || part("scriptFinished") == true }
		try XCTSkipUnless(stands, "only Linux lets a program stand between itself and the system")
		XCTAssertTrue(holder.holds)
		for _ in 0..<300 where !asked { usleep(LauncherTimings.testFastPoll.microseconds) }
		XCTAssertFalse(asked)
		holder.release()
		LeaseGuardianFixture.until("it ends") { part("scriptFinished") == true }
		XCTAssertTrue(asked)
		XCTAssertEqual(try desk.poll(), "cancelled")
	}

	/// Counts the looks of the launcher at itself that follow the one during which the lock was taken.
	private func holdAtTheLook(_ moment: @escaping () -> Bool) -> () -> Int {
		var after = 0
		desk.look = { [unowned self] in if holder.holds { after += 1 } else if moment() { hold() } }
		return { after }
	}

	func testTheStopIsReadInItsTurnBeforeTheHelperIsAsked() throws {
		let isolate = desk.fixture.system.isolate
		var alone = false
		desk.fixture.system.isolate = { let done = isolate(); alone = done; return done }
		try desk.acquire()
		let looks = holdAtTheLook { alone }
		try assertWaits({ looks() > 0 }, thenIs: "cancelled")
		XCTAssertGreaterThan(looks(), 0)
	}

	func testTheMeetingPlaceIsKeptInItsTurn() throws {
		try desk.acquire()
		let looks = holdAtTheLook { [unowned self] in (try? desk.places().isEmpty) == false }
		try assertWaits({ looks() > 0 }, thenIs: "cancelled")
		XCTAssertGreaterThan(looks(), 0)
	}

	func testThePromptIsMadeInItsTurn() throws {
		let prompt = desk.fixture.system.prompt
		var made = false
		desk.fixture.system.prompt = { made = true; return prompt($0) }
		try desk.acquire()
		_ = holdAtTheLook { [unowned self] in (part("channel") as Desk.Channel?) != nil }
		try assertWaits({ made }, thenIs: "cancelled")
		XCTAssertTrue(made)
	}

	func testTheAnswerOfThePromptIsKeptInItsTurn() throws {
		desk.fixture.prompted = { [unowned self] _ in hold(); return [NSAppleScript.errorNumber: -128] }
		try desk.acquire()
		try assertWaits({ part("cancelled") == true }, thenIs: "cancelled")
	}
}
#endif
