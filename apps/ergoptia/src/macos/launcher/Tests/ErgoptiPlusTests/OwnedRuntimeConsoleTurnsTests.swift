// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeConsoleTurnsTests.swift

// ==============================================================================
// MODULE: Owned Runtime Console Turns Tests
// DESCRIPTION:
// The Console asked by one thread while its own worker, or another caller, is in
// the middle of a look: each one waits for the other, so nobody is answered from
// a half-made change. The child is a process of the test; the session, the token
// and the native owner are the test's word.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeConsoleTurnsTests: XCTestCase {
	private typealias Console = OwnedRuntimeUserConsoleOwner
	private var fixture: OwnedRuntimeInstalledPeerFixture!
	private var peer: OwnedRuntimeInstalledPeerOwner!
	private var configuration = Console.Configuration(), session = Console.Session(), program = Console.Program()

	/// What the closures answer and count, read by every thread.
	private let lock = NSLock()
	private var hooks: [String: () -> Void] = [:], counts: [String: Int] = [:]
	/// The thread of the last call made apart from the test.
	private var caller: pthread_t?
	private var process: pid_t = 0, held: [Int32] = [], receipt = ergopti_owned_program_receipt(), givenBack = true

	private func locked<T>(_ body: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return body() }
	private func note(_ call: String) {
		let hook: (() -> Void)? = locked { counts[call, default: 0] += 1; return hooks.removeValue(forKey: call) }
		hook?()
	}
	private func times(_ call: String) -> Int { locked { counts[call] ?? 0 } }
	/// The child ends, and both of its outputs with it.
	private func end() {
		locked {
			guard process > 0 else { return }
			OwnedRuntimeInstalledPeerFixture.end(process); process = 0
			held.forEach { _ = Darwin.close($0) }; held = []
			receipt.leader_exited = true; receipt.retired = true
		}
	}

	override func setUpWithError() throws {
		fixture = try OwnedRuntimeInstalledPeerFixture()
		let root = fixture.launcher.parent.path
		configuration.acquire = { OpaquePointer(bitPattern: 0x10) }
		configuration.route = { _ in (getpid(), 501, root) }
		configuration.capture = { _ in true }
		configuration.current = { _ in self.note("configuration"); return true }
		configuration.release = { _ in self.note("release"); return true }
		session.leader = { self.note("leader"); return true }
		session.users = { (501, 501) }
		session.console = { self.note(self.locked { self.caller == pthread_self() } ? "caller" : "console"); return ("someone", 501) }
		session.account = { ($0, "someone", "/home/someone") }
		program.prepare = { _, _, streams in
			let child = (try? OwnedRuntimeInstalledPeerFixture.child()) ?? 0
			self.locked { self.held = streams.dropFirst().map { fcntl($0, F_DUPFD_CLOEXEC, 3) }; self.process = child }
			return (0, OpaquePointer(bitPattern: 0x20))
		}
		program.identity = { _ in ergopti_owned_program_observe(self.locked { self.process }) }
		program.activate = { _ in var answer = ergopti_owned_program_receipt(); answer.active = true; return answer }
		program.cancel = { _ in self.end() }
		program.poll = { _ in self.note("poll"); return self.locked { self.receipt } }
		program.destroy = { _ in self.note("destroy"); return self.locked { self.givenBack } }
		let name = fixture.installation.surroundings.identifier
		fixture.installation.surroundings.identifier = { self.note("runtime"); return name() }
		try fixture.recognize(.console)
		peer = try XCTUnwrap(fixture.acquire())
	}
	override func tearDownWithError() throws {
		peer?.requestRetirement(); end()
		fixture?.installation = .init()
		try fixture?.remove()
	}

	private func acquire() throws -> Console {
		try XCTUnwrap(Console.acquire(peer: peer, configuration: configuration, session: session, program: program))
	}
	private func until(_ name: String, line: UInt = #line, _ reached: () -> Bool) {
		let deadline = Date(timeIntervalSinceNow: 20)
		while !reached() && Date() < deadline { usleep(LauncherTimings.testFastPoll.microseconds) }
		XCTAssertTrue(reached(), name, line: line)
	}
	private func running() throws -> Console {
		let console = try acquire()
		XCTAssertTrue(console.requestStart())
		until("running") { console.current() }
		return console
	}

	/// A thread stopped at one of its calls until the test lets it go on.
	private final class Stop {
		private let reached = DispatchSemaphore(value: 0), go = DispatchSemaphore(value: 0)
		func here() { reached.signal(); go.wait() }
		func wait(line: UInt = #line) { XCTAssertEqual(reached.wait(timeout: .now() + 20), .success, line: line) }
		func release() { go.signal() }
	}
	/// Plans a stop at the next time `call` is made.
	private func stop(at call: String) -> Stop { let stop = Stop(); locked { hooks[call] = stop.here }; return stop }
	/// Runs a call on a thread of its own.
	/// - Returns: A wait for its end, for so many milliseconds at most, that says whether it was reached.
	private func apart(_ call: @escaping () -> Void) -> (Int) -> Bool {
		let started = DispatchSemaphore(value: 0), over = DispatchSemaphore(value: 0)
		Thread.detachNewThread {
			self.locked { self.caller = pthread_self() }
			started.signal(); call(); over.signal()
		}
		started.wait()
		return { over.wait(timeout: .now() + .milliseconds($0)) == .success }
	}
	/// Long enough for a call that nobody holds back, and for one that must be waited for.
	private static let free = 150, long = 20_000

	func testEveryQuestionWaitsForTheWorkersLook() throws {
		let questions: [(String, (Console) -> Void)] = [
			("current", { _ = $0.current() }), ("retired", { XCTAssertFalse($0.retired()) }), ("failure", { XCTAssertNil($0.failure()) }),
			("a second start", { XCTAssertFalse($0.requestStart()) }), ("a stop", { $0.requestRetirement() }),
		]
		for (name, question) in questions {
			locked { receipt = ergopti_owned_program_receipt() }
			let console = try acquire(), leader = stop(at: "leader")
			XCTAssertTrue(console.requestStart())
			leader.wait()
			// The next look at the configuration is the worker's.
			let look = stop(at: "configuration")
			leader.release(); look.wait()
			let answered = apart { question(console) }
			XCTAssertFalse(answered(Self.free), name)
			look.release()
			XCTAssertTrue(answered(Self.long), name)
			console.requestRetirement()
			until("ended after \(name)") { console.retired() }
		}
	}

	/// A start holds the Console until it is accepted: an end asked meanwhile comes after it.
	func testAnEndWaitsForTheStartBeingAccepted() throws {
		let console = try acquire(), look = stop(at: "configuration")
		let accepted = apart { XCTAssertTrue(console.requestStart()) }
		look.wait()
		let ended = apart { console.requestRetirement() }
		XCTAssertFalse(ended(Self.free))
		look.release()
		XCTAssertTrue(accepted(Self.long)); XCTAssertTrue(ended(Self.long))
		until("ended") { console.retired() }
	}

	/// Two starts at once: one of them is accepted.
	func testASecondStartWaitsForTheFirst() throws {
		let console = try acquire(), look = stop(at: "configuration")
		let first = apart { XCTAssertTrue(console.requestStart()) }
		look.wait()
		let second = apart { XCTAssertFalse(console.requestStart()) }
		XCTAssertFalse(second(Self.free))
		look.release()
		XCTAssertTrue(first(Self.long)); XCTAssertTrue(second(Self.long))
		console.requestRetirement()
		until("ended") { console.retired() }
	}

	/// Stops the worker at its next poll, a caller in the middle of its own look, then lets the worker go on.
	/// - Parameters:
	///   - prepare: What changes for the worker meanwhile.
	///   - inside: Asked by that caller, before its look ends, once the worker had time to do what it may.
	private func whileACallerLooks(_ console: Console, prepare: () -> Void = {}, inside: @escaping () -> Void) {
		let poll = stop(at: "poll"); poll.wait()
		let look = Stop()
		locked { hooks["caller"] = { look.here(); inside() } }
		let answered = apart { _ = console.current() }
		look.wait()
		prepare()
		poll.release()
		usleep(LauncherTimings.testLateRelaunchSettle.microseconds)
		look.release()
		XCTAssertTrue(answered(Self.long))
	}

	/// The worker asks whether it must stop before anything else, and waits for the answer.
	func testTheWorkerWaitsForACallersLook() throws {
		let console = try running()
		var asked = -1
		whileACallerLooks(console, prepare: { self.locked { self.counts = [:] } }) { asked = self.times("console") }
		XCTAssertEqual(asked, 0, "nobody else looks at the screen meanwhile")
		console.requestRetirement()
		until("ended") { console.retired() }
	}

	func testAFailureIsNotedAfterACallersLook() throws {
		let console = try running()
		var during: Console.Failure?, destroyed = -1
		whileACallerLooks(console, prepare: { self.end(); self.locked { self.receipt.error_code = ESRCH } }) {
			during = console.failure(); destroyed = self.times("destroy")
		}
		XCTAssertNil(during)
		XCTAssertEqual(destroyed, 0)
		until("ended") { console.retired() }
		XCTAssertEqual(console.failure(), .process)
	}

	/// A child that cannot be given back is a debt, noted too after the look under way.
	func testADebtIsNotedAfterACallersLook() throws {
		let console = try running(), destroy = stop(at: "destroy")
		// The kernel has nothing left of it and its outputs have ended, though nobody saw its leader exit.
		locked { givenBack = false; held.forEach { _ = Darwin.close($0) }; held = []; receipt.retired = true }
		destroy.wait()
		let look = Stop()
		var during: Console.Failure?
		locked { hooks["caller"] = { look.here(); during = console.failure() } }
		let answered = apart { XCTAssertTrue(console.current(), "it still ran when this look began") }
		look.wait()
		destroy.release()
		usleep(LauncherTimings.testLateRelaunchSettle.microseconds)
		look.release()
		XCTAssertTrue(answered(Self.long))
		XCTAssertNil(during)
		until("given up") { console.failure() == .cleanup }
		XCTAssertFalse(console.retired())
		XCTAssertFalse(console.current(), "given up, though its process is still there")
	}

	/// Giving the program back waits for a look at the runtime: until then nobody is told how it ends.
	func testTheEndIsToldOnceTheProgramIsGivenBack() throws {
		let console = try running(), peer = try XCTUnwrap(peer), runtime = Stop()
		var looked: ((Int) -> Bool)?
		locked { hooks["release"] = {
			self.locked { self.hooks["runtime"] = runtime.here }
			looked = self.apart { XCTAssertTrue(peer.current()) }
			runtime.wait()
		} }
		console.requestRetirement()
		until("asked to give back") { self.times("release") == 1 && self.locked { looked != nil } }
		let answered = apart { XCTAssertTrue(console.retired()) }
		XCTAssertFalse(answered(Self.free))
		runtime.release()
		XCTAssertTrue(answered(Self.long))
		XCTAssertEqual(looked?(Self.long), true)
	}

	// ===============================
	// ===============================
	// ======= 3/ Early Ends  ========
	// ===============================
	// ===============================

	/// A stop asked before the worker begins: it looks at nothing any more, and nothing failed.
	func testAStopAskedBeforeTheWorkerBeginsLooksAtNothing() throws {
		var console: Console?
		// The worker waits while this thread is in a question: there the start, then the stop, are asked.
		configuration.current = { [note] _ in
			guard let asked = console else { note("configuration"); return true }
			console = nil
			XCTAssertTrue(asked.requestStart())
			asked.requestRetirement()
			return false
		}
		let owner = try acquire()
		console = owner
		XCTAssertFalse(owner.requestStart(), "the outer question was answered no")
		until("ended") { owner.retired() }
		XCTAssertNil(owner.failure(), "asked for, not a failure")
		XCTAssertEqual(times("leader"), 0)
	}

	/// A stop asked while the worker reads the account: nothing is prepared any more, and nothing failed.
	func testAStopAskedBeforeThePreparationIsNoFailure() throws {
		var console: Console?, prepared = false
		let account = session.account, prepare = program.prepare
		session.account = { user in console?.requestRetirement(); return account(user) }
		program.prepare = { image, words, streams in self.locked { prepared = true }; return prepare(image, words, streams) }
		let owner = try acquire()
		console = owner
		XCTAssertTrue(owner.requestStart())
		until("ended") { owner.retired() }
		XCTAssertNil(owner.failure(), "asked for, not a failure")
		XCTAssertFalse(locked { prepared })
	}

	/// A stop asked while the child is prepared is the reason of its end, whoever that child is.
	func testAStopDuringThePreparationBlamesNobody() throws {
		var console: Console?
		let prepare = program.prepare
		program.prepare = { image, words, streams in console?.requestRetirement(); return prepare(image, words, streams) }
		let owner = try acquire()
		console = owner
		fixture.forgetGuestFile()
		XCTAssertTrue(owner.requestStart())
		until("ended") { owner.retired() }
		XCTAssertNil(owner.failure())
	}

	/// The open program itself is lost: the runtime still stands, yet the child is not to blame.
	func testAProgramNoLongerHeldEndsTheConsoleWithoutBlamingItsChild() throws {
		let console = try running()
		let image = try XCTUnwrap(Mirror(reflecting: console).children.first { $0.label == "image" }?.value)
		let number = try XCTUnwrap(Mirror(reflecting: image).superclassMirror?.children.first { $0.label == "descriptor" }?.value as? Int32)
		let other = Darwin.open("/dev/null", O_RDONLY)
		XCTAssertEqual(dup2(other, number), number)
		Darwin.close(other)
		XCTAssertTrue(try XCTUnwrap(peer).current())
		until("ended") { console.retired() }
		XCTAssertNil(console.failure())
	}

	/// The configuration is looked at once more just before the child is let go: one bad answer there ends it all.
	func testAConfigurationLostAtTheVeryLastLookEndsTheChild() throws {
		var prepared = false, looks = 0
		let prepare = program.prepare
		program.prepare = { image, words, streams in self.locked { prepared = true }; return prepare(image, words, streams) }
		// After the preparation: one look with everything else, then this one alone.
		configuration.current = { _ in self.locked { looks += prepared ? 1 : 0; return looks != 2 } }
		var activated = false
		let activate = program.activate
		program.activate = { child in activated = true; return activate(child) }
		let console = try acquire()
		XCTAssertTrue(console.requestStart())
		until("ended") { console.retired() }
		XCTAssertFalse(activated)
		XCTAssertNil(console.failure())
	}

	/// Another person at the screen for one look, just before the child is let go: it all ends, even if they leave again.
	func testAnotherPersonAtTheScreenForThatLookEndsTheChild() throws {
		var prepared = false, looks = 0
		let prepare = program.prepare
		program.prepare = { image, words, streams in self.locked { prepared = true }; return prepare(image, words, streams) }
		session.console = { self.locked { looks += prepared ? 1 : 0; return ("someone", prepared && looks == 1 ? 502 : 501) } }
		let console = try acquire()
		XCTAssertTrue(console.requestStart())
		until("ended") { console.retired() }
		XCTAssertEqual(console.failure(), .guest)
	}

	/// The worker is named for a crash report, and rests between two looks at its child.
	func testTheWorkerIsNamedAndRestsBetweenTwoLooks() throws {
		let console = try running()
		let worker = Mirror(reflecting: console).children.first { $0.label == "worker" }?.value as? DispatchQueue
		XCTAssertEqual(worker?.label, Identifiers.ServiceLabels.macosCore + ".console-owner")
		let before = times("poll"), start = Date()
		usleep(LauncherTimings.testLateRelaunchSettle.microseconds)
		let looks = times("poll") - before, rest = Double(LauncherTimings.ownedRuntimeConsolePoll.microseconds) / 1_000_000
		XCTAssertLessThanOrEqual(Double(looks), Date().timeIntervalSince(start) / rest + 1)
		console.requestRetirement()
		until("ended") { console.retired() }
	}

	/// Waits for everything a Console has given its worker.
	private func drain(_ console: Console) throws {
		try XCTUnwrap(Mirror(reflecting: console).children.first { $0.label == "worker" }?.value as? DispatchQueue).sync {}
	}

	/// A Console stopped by the very answers its start waits for ends once: its folder is given back one time.
	func testAConsoleStoppedDuringItsOwnStartEndsOnce() throws {
		for given in [true, false] {
			configuration.release = { _ in self.note("release"); return given }
			let console = try acquire(), before = times("release")
			locked { hooks["configuration"] = { self.locked { self.hooks["configuration"] = { console.requestRetirement() } } } }
			_ = console.requestStart()
			try drain(console)
			XCTAssertEqual(times("release") - before, 1, "given back once, \(given)")
			XCTAssertEqual(console.retired(), given)
			if !given { XCTAssertEqual(console.failure(), .cleanup) }
			XCTAssertFalse(console.current())
		}
	}

	/// While its folder is being given back, a Console is no longer the running one, and asks nothing about that folder.
	func testAConsoleThatGivesItsFolderBackIsNotCurrent() throws {
		let console = try running()
		var current: Bool?, asked: Int?
		locked { hooks["release"] = {
			let before = self.times("configuration"); current = console.current(); asked = self.times("configuration") - before
		} }
		// The system calls it over while the program itself still lives.
		locked { receipt.leader_exited = true; receipt.retired = true; held.forEach { _ = Darwin.close($0) }; held = [] }
		until("ended") { console.retired() }
		XCTAssertEqual(current, false)
		XCTAssertEqual(asked, 0)
	}

	/// Two starts at once: the second finds what the first left behind, and gives nothing back under it.
	func testASecondStartLeavesTheDebtOfTheFirst() throws {
		locked { givenBack = false }
		// The launcher is its session's leader for the first of them only.
		session.leader = { self.note("leader"); return self.times("leader") == 1 }
		let console = try acquire(), before = times("leader")
		XCTAssertEqual(before, 0)
		locked { hooks["configuration"] = { _ = console.requestStart() } }
		_ = console.requestStart()
		until("child") { self.locked { self.process > 0 } }
		end()
		try drain(console)
		XCTAssertEqual(times("leader"), 2, "both had their turn")
		XCTAssertEqual(times("release"), 0)
		XCTAssertFalse(console.retired())
	}
}
#endif
