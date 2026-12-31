// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportMainRequestTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Main Request Tests
// DESCRIPTION:
// One request as its caller sees it: who may make it, what it answers when it is
// refused, stopped or asked again after its end, and that two threads never use
// it at the same moment.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportMainRequestTests: XCTestCase {
	private typealias Desk = VHIDReportMainDesk
	private typealias Fixture = VHIDReportLauncherFixture
	private typealias Operation = VHIDReportMainDesk.Operation
	private var desk: VHIDReportMainDesk!
	private var before: Set<Int32> = []
	private let cancelled: NSDictionary = [NSAppleScript.errorNumber: -128]

	override func setUpWithError() throws { before = openDescriptors(); desk = try Desk() }
	override func tearDownWithError() throws { try finish() }
	private func finish() throws { try desk?.remove(); desk = nil; VHIDReportFixture.close(since: before) }
	private func renew() throws { try finish(); desk = try Desk() }
	private func start() throws -> Bool { try offMainThread { [desk] in desk!.operation.start() } }

	/// Whoever may not ask is told so before anything is held, and is not made good afterwards.
	func testSomebodyWhoMayNotAskIsRefusedAtOnce() throws {
		let changes: [(String, () -> Void)] = [
			("root", { self.desk.fixture.users = (0, 0) }), ("another effective user", { self.desk.fixture.users = (501, 0) }),
			("other words", { self.desk.fixture.system.report.arguments = { ["launcher", "--other"] } }),
		]
		for (name, change) in changes {
			let launcher = desk.fixture.system.launcher
			var asked = 0
			desk.fixture.system.launcher = { asked += 1; return launcher() }
			change()
			try desk.acquire()
			XCTAssertEqual(asked, 0, name)
			desk.fixture.users = (501, 501)
			XCTAssertEqual(try desk.poll(), "unavailable", name)
			XCTAssertTrue(desk.operation.retired(), name)
			try renew()
		}
	}

	func testALauncherLostWhileItAsksIsRefusedForGood() throws {
		desk.look = Desk.at(2) { [desk] in desk!.fixture.users = (0, 0) }
		try desk.acquire()
		desk.fixture.users = (501, 501)
		XCTAssertFalse(try start())
		XCTAssertEqual(try desk.poll(), "unavailable")
		XCTAssertEqual(desk.fixture.scripts, [])
	}

	/// The publisher answers for the launcher three times before anything is started: lost once, nothing is.
	func testAPublisherLostAtAnyLookStartsNothing() throws {
		var questions = 0, lost = 0
		func launcher() -> OwnedRuntimePublisherIdentity? {
			var there = desk.fixture.launcher.surroundings()
			there.users = { questions += 1; return questions == lost ? (0, 0) : (501, 501) }
			let found = try? OwnedRuntimePublisherIdentity.acquire(role: .launcher, protected: false, in: there).get()
			questions = 0
			return found
		}
		let one = try XCTUnwrap(launcher())
		XCTAssertTrue(one.current())
		let single = questions
		XCTAssertGreaterThan(single, 0); XCTAssertTrue(one.retire())
		for question in 1...3 * single {
			lost = 0
			desk.fixture.system.launcher = { let found = launcher(); lost = question; return found }
			try desk.acquire()
			XCTAssertFalse(try start(), "\(question)")
			XCTAssertEqual(try desk.poll(), "unavailable", "\(question)")
			XCTAssertEqual(desk.fixture.scripts, [], "\(question)")
			try renew()
		}
	}

	/// A launcher whose own birth the system could not tell is not believed later.
	func testALauncherWithoutABirthIsNotBelieved() throws {
		var former = rlimit(), known = false
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
		let launcher = desk.fixture.system.launcher, principal = desk.fixture.system.report.surroundings.principal
		// Some systems need a free number to tell it: none is left between these two questions.
		desk.fixture.system.launcher = {
			let found = launcher()
			var tight = former
			tight.rlim_cur = Desk.limit(sparing: 0)
			XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &tight), 0)
			known = ergopti_owned_program_observe(getpid()).error_code == 0
			return found
		}
		desk.fixture.system.report.surroundings.principal = { XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &former), 0); return principal() }
		desk.fixture.prompted = { [cancelled] _ in cancelled }
		try desk.acquire()
		XCTAssertEqual(try start(), known)
		if known { LeaseGuardianFixture.until("it ends") { Desk.part(desk.operation!, "scriptFinished") == true } }
	}

	func testARefusedRequestSaysSoEvenOnceItHasEnded() throws {
		try desk.acquire()
		desk.operation.requestStop()
		XCTAssertFalse(try start())
		XCTAssertTrue(desk.retire())
		XCTAssertEqual(try desk.poll(), "unavailable")
	}

	/// Once it has ended its answer costs nothing, not even on the main thread.
	func testAnEndedRequestAnswersEverywhere() throws {
		desk.fixture.prompted = { [cancelled] _ in cancelled }
		try desk.begin()
		XCTAssertEqual(String(describing: desk.operation.poll()), "unavailable", "the main thread is not blocked before the end")
		XCTAssertEqual(try desk.poll(), "cancelled")
		XCTAssertEqual(String(describing: desk.operation.poll()), "cancelled")
	}

	/// A stop is said to the helper at once, not at the next look.
	func testAStopIsSaidAtOnce() throws {
		try desk.meet()
		let end = try desk.enter()
		desk.operation.requestStop()
		let word = end.receive(64, within: 1_000)
		XCTAssertEqual(word.count, 64)
		XCTAssertEqual(word.dropFirst(9).first, 2)
	}

	/// Nothing is given back while the request is at work, even before its first helper.
	func testARequestAtWorkDoesNotEnd() throws {
		let helper = desk.fixture.system.helper
		var ended: [Bool] = []
		desk.fixture.system.helper = { [desk] in ended.append(desk!.retire()); return helper() }
		desk.fixture.prompted = { [desk, cancelled] _ in ended.append(desk!.retire()); return cancelled }
		try desk.begin()
		XCTAssertEqual(ended, [false, false])
		XCTAssertFalse(desk.operation.retired())
		XCTAssertEqual(try desk.poll(), "cancelled")
	}

	/// The prompt could not be made: a report said meanwhile by whoever came is not the administrator's.
	func testAReportWithoutAPromptIsNotBelieved() throws {
		let prompt = desk.fixture.system.prompt
		var heard = 0
		desk.fixture.system.prompt = { [desk] script in
			_ = prompt(script)
			let desk = desk!
			desk.fixture.place = desk.fixture.stage
			guard let end = try? VHIDReportEnd.connect(desk.fixture.route) else { XCTFail("nobody waits"); return nil }
			XCTAssertEqual(try? desk.poll(), "pending")
			let request = end.receive(64)
			heard = request.count
			end.send(Fixture.frame([1, 1, 1, 1, 1, 1, 1, 1], to: request))
			desk.fixture.child.end(0)
			return nil
		}
		try desk.begin()
		XCTAssertEqual(heard, 64)
		XCTAssertEqual(try desk.poll(), "cleanupPending")
	}

	// =========================================
	// ===== Two threads and one request =====
	// =========================================

	/// Holds this in the middle of its look at the launcher while `during` runs, then lets it end.
	private func holding(_ held: @escaping () -> Void, during: () throws -> Void) rethrows {
		let entered = DispatchSemaphore(value: 0), leave = DispatchSemaphore(value: 0), ended = DispatchSemaphore(value: 0)
		var holder: Thread?
		desk.look = { if holder != nil, Thread.current === holder { holder = nil; entered.signal(); leave.wait() } }
		let thread = Thread { held(); ended.signal() }
		holder = thread
		thread.start()
		entered.wait()
		defer { ended.wait() }
		defer { leave.signal() }
		try during()
	}
	/// None of these answers before the one that is held; then all do.
	private func assertOneAtATime(_ held: @escaping () -> Void, _ uses: [(String, () -> Void)], line: UInt = #line) {
		let lock = NSLock(), all = DispatchGroup()
		var answered: [String] = []
		holding(held) {
			for (name, use) in uses {
				all.enter()
				Thread.detachNewThread { use(); lock.withLock { answered.append(name) }; all.leave() }
			}
			usleep(LauncherTimings.testLateRelaunchSettle.microseconds)
			XCTAssertEqual(lock.withLock { answered }, [], line: line)
		}
		XCTAssertEqual(all.wait(timeout: .now() + 10), .success, line: line)
	}

	func testOneThreadAtATimeUsesTheRequest() throws {
		try desk.meet()
		let operation = desk.operation!
		assertOneAtATime({ _ = operation.poll() }, [
			("start", { _ = operation.start() }), ("stop", { operation.requestStop() }), ("poll", { _ = operation.poll() }),
			("retire", { _ = operation.retire() }), ("retired", { _ = operation.retired() }),
		])
	}

	/// The same while the prompt is still open: whoever wants to end the request waits for the poll that has begun.
	func testNobodyEndsTheRequestDuringAPoll() throws {
		desk.fixture.prompted = { [unowned self, cancelled] _ in
			let operation = desk.operation!
			assertOneAtATime({ _ = operation.poll() }, [("retire", { _ = operation.retire() })])
			return cancelled
		}
		try desk.begin()
		XCTAssertEqual(try desk.poll(), "cancelled")
	}

	/// The main thread is told at once that it may not poll, but only once the thread that polls is done.
	func testTheMainThreadWaitsForAPollThatHasBegun() throws {
		try desk.meet()
		let operation = desk.operation!, lock = NSLock(), entered = DispatchSemaphore(value: 0), ended = DispatchSemaphore(value: 0)
		var left = false, once = false
		desk.look = {
			guard !once, !Thread.isMainThread else { return }
			once = true
			entered.signal(); usleep(LauncherTimings.testLateRelaunchSettle.microseconds)
			lock.withLock { left = true }
		}
		Thread.detachNewThread { _ = operation.poll(); ended.signal() }
		entered.wait()
		XCTAssertEqual(String(describing: operation.poll()), "unavailable")
		XCTAssertTrue(lock.withLock { left })
		ended.wait()
	}

	/// The helper is let in, and a stop is asked at that very moment: it hears its request first, then the stop.
	func testAStopDuringAPollComesAfterIt() throws {
		var words: [UInt8?] = []
		desk.fixture.prompted = { [desk, cancelled] fixture in
			let operation = desk!.operation!, end = try VHIDReportEnd.connect(fixture.route)
			let entered = DispatchSemaphore(value: 0), leave = DispatchSemaphore(value: 0), ended = DispatchGroup()
			desk!.peered = Desk.at(1) { entered.signal(); leave.wait() }
			let uses: [() -> Void] = [{ _ = operation.poll() }, { operation.requestStop() }]
			for use in uses {
				ended.enter()
				Thread.detachNewThread { use(); ended.leave() }
				// The second one comes while the first one is held.
				_ = entered.wait(timeout: .now() + 0.15)
			}
			leave.signal()
			XCTAssertEqual(ended.wait(timeout: .now() + 10), .success)
			for _ in 0..<2 { words.append(end.receive(64).dropFirst(9).first) }
			fixture.child.end(0)
			return cancelled
		}
		try desk.begin()
		XCTAssertEqual(words, [1, 2])
	}

	/// The end waits for a look at the launcher that another thread has begun.
	func testTheLauncherIsNotGivenBackDuringALook() throws {
		desk.fixture.prompted = { [cancelled] _ in cancelled }
		try desk.meet()
		let operation = desk.operation!, expectation = desk.expectation!, channel = desk.channel!
		assertOneAtATime({ _ = expectation.belongs(to: channel) }, [("belongs", { _ = expectation.belongs(to: channel) }), ("retire", { _ = operation.retire() })])
		XCTAssertTrue(operation.retired())
	}

	/// A thread that polls at the very moment the prompt is ready is waited for: a stop could still come from there.
	func testThePromptWaitsForAPollThatHasBegun() throws {
		let prompt = desk.fixture.system.prompt, ready = DispatchSemaphore(value: 0), go = DispatchSemaphore(value: 0), lock = NSLock()
		var opened = false
		desk.fixture.system.prompt = { [cancelled] script in
			_ = prompt(script)
			ready.signal(); go.wait()
			return { lock.withLock { opened = true }; return cancelled }
		}
		try desk.acquire()
		XCTAssertTrue(try start())
		ready.wait()
		let operation = desk.operation!
		holding({ _ = operation.poll() }) {
			go.signal()
			usleep(LauncherTimings.testLateRelaunchSettle.microseconds)
			XCTAssertFalse(lock.withLock { opened })
		}
		LeaseGuardianFixture.until("the prompt opens") { lock.withLock { opened } }
		LeaseGuardianFixture.until("it ends") { Desk.part(operation, "scriptFinished") == true }
	}

	/// Requests made and ended by several threads at once are all kept, then all let go.
	func testRequestsOfSeveralThreadsAreAllCounted() throws {
		desk.fixture.users = (0, 0)
		let result = Desk.crowd(make: { [desk] in Operation.acquire(in: desk!.fixture.system) }, end: { $0.retire() })
		XCTAssertEqual(result.lost, 0); XCTAssertEqual(result.refused, 0); XCTAssertEqual(result.kept, 0)
	}

	/// The launcher rests between two looks at a prompt that waits for its password.
	func testTheLauncherRestsWhileThePasswordIsAsked() throws {
		var looks = 0, during = 0, took = 0.0
		desk.look = { looks += 1 }
		desk.fixture.prompted = { [cancelled] _ in
			let first = looks, began = ProcessInfo.processInfo.systemUptime
			usleep(LauncherTimings.testGuardianSettle.microseconds)
			during = looks - first; took = ProcessInfo.processInfo.systemUptime - began
			return cancelled
		}
		XCTAssertEqual(try offMainThread { [system = desk.fixture.system] in Operation.run(arguments: ["launcher", Fixture.role], in: system) }, 1)
		XCTAssertGreaterThan(during, 0)
		// No poll of a door nobody came to looks more than four times.
		XCTAssertLessThan(Double(during), 4 * (took / LauncherTimings.vhidReportMainPoll.seconds + 3))
	}

	private final class Farewell { let said: () -> Void; init(_ said: @escaping () -> Void) { self.said = said }; deinit { said() } }

	/// The administrator's shell returns in the middle of a step: that step does not know it yet, the next one does.
	func testAStepIsNotCutByTheEndOfTheShell() throws {
		let desk = self.desk!, open = DispatchSemaphore(value: 0), leave = DispatchSemaphore(value: 0), inside = DispatchSemaphore(value: 0), over = DispatchSemaphore(value: 0)
		var end: VHIDReportEnd?, answer = ""
		desk.fixture.prompted = { fixture in
			end = try VHIDReportEnd.connect(fixture.route)
			open.signal(); leave.wait()
			return nil
		}
		// The prompt is let go after its answer was kept, just before its thread says that it is done.
		let prompt = desk.fixture.system.prompt
		desk.fixture.system.prompt = { source in
			guard let shown = prompt(source) else { return nil }
			let farewell = Farewell {
				Thread.detachNewThread { answer = String(describing: desk.operation!.poll()); over.signal() }
				XCTAssertEqual(inside.wait(timeout: .now() + 20), .success)
			}
			return { withExtendedLifetime(farewell) { shown() } }
		}
		try desk.acquire()
		XCTAssertTrue(try start())
		XCTAssertEqual(open.wait(timeout: .now() + 20), .success)
		XCTAssertEqual(try desk.poll(), "pending")
		XCTAssertEqual(end?.receive(64).count, 64)
		desk.look = Desk.at(1) {
			inside.signal()
			// Long enough for the other thread to say it, if it did not wait for this step.
			for _ in 0..<100 where Desk.part(desk.operation!, "scriptFinished") != true { usleep(LauncherTimings.testFastPoll.microseconds) }
		}
		leave.signal()
		XCTAssertEqual(over.wait(timeout: .now() + 30), .success)
		XCTAssertEqual(answer, "pending")
		LeaseGuardianFixture.until("the shell is known to be over") { Desk.part(desk.operation!, "scriptFinished") == true }
		XCTAssertEqual(try desk.poll(), "cleanupPending")
	}

	/// A request that has ended is not started again, and nothing more is asked about who runs the launcher.
	func testAnEndedRequestAsksNothingMore() throws {
		try desk.acquire()
		XCTAssertTrue(desk.retire())
		var started = true
		XCTAssertEqual(desk.looks { do { started = try start() } catch { XCTFail("\(error)") } }, 0)
		XCTAssertFalse(started)
	}

	/// Once a request has ended, the launcher's identity is let go with it, even while somebody still keeps the request.
	func testAnEndedRequestKeepsNoIdentity() throws {
		let desk = try VHIDReportMainDesk()
		defer { try? desk.remove() }
		weak var identity: OwnedRuntimePublisherIdentity?
		let launcher = desk.fixture.system.launcher
		desk.fixture.system.launcher = { let made = launcher(); identity = made; return made }
		try desk.acquire()
		XCTAssertNotNil(identity)
		XCTAssertTrue(desk.retire())
		XCTAssertNil(identity)
		XCTAssertTrue(desk.operation.retired())
	}

	/// The words an administrator shell ends with, as the log and the field reports read them.
	func testTheStepThatFailedIsReadFromItsLine() {
		for (line, step) in [("ergopti-step=stage_signature status=3", "stage_signature"), ("sh: no\nergopti-step=helper status=75\n", "helper")] {
			XCTAssertEqual(OwnedRuntimeInstallMainOperation.failedStep(line), step)
		}
		XCTAssertNil(OwnedRuntimeInstallMainOperation.failedStep("stage_signature status=3"))
	}
}
#endif
