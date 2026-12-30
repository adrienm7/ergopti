// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeConsoleSessionTests.swift

// ==============================================================================
// MODULE: Owned Runtime Console Session Tests
// DESCRIPTION:
// The Console runs for the person at the screen, from the pinned runtime and its
// private configuration folder, and nothing of it is left once it ends. The child,
// its outputs and its death are real; the session and the token are the test's.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

/// A child prepared, let go and ended by the owner, as the kernel would answer for it.
private final class ConsoleChild {
	private let lock = NSLock()
	private var process: pid_t = 0, held: [Int32] = []
	private var variables: [String] = [], calls: [String] = [], receipt = ergopti_owned_program_receipt()
	/// What the native owner answers instead, when a test asks for it.
	var status: Int32 = 0, spawns = true, refusal: ((inout ergopti_owned_program_receipt) -> Void)?, givenBack = true
	/// Runs while the owner waits for that call.
	var during: [String: () -> Void] = [:]

	private func note<T>(_ call: String, _ body: () -> T) -> T {
		during[call]?()
		lock.lock(); defer { lock.unlock() }
		calls.append(call)
		return body()
	}
	/// Each call once, in order; the polls are left out.
	var steps: [String] { lock.lock(); defer { lock.unlock() }; return calls }
	var environment: [String] { lock.lock(); defer { lock.unlock() }; return variables }
	var outputs: [Int32] { lock.lock(); defer { lock.unlock() }; return held }

	func program() -> OwnedRuntimeUserConsoleOwner.Program {
		var program = OwnedRuntimeUserConsoleOwner.Program()
		let handle = OpaquePointer(bitPattern: 0x20)!
		program.prepare = { _, environment, streams in
			self.note("prepare") {
				guard self.spawns else { return (self.status, nil) }
				self.variables = environment
				self.held = streams.dropFirst().map { fcntl($0, F_DUPFD_CLOEXEC, 3) }
				self.process = (try? OwnedRuntimeInstalledPeerFixture.child()) ?? 0
				return (self.status, handle)
			}
		}
		program.identity = { _ in ergopti_owned_program_observe(self.process) }
		program.activate = { _ in
			self.note("activate") { var answer = ergopti_owned_program_receipt(); answer.active = true; self.refusal?(&answer); return answer }
		}
		program.cancel = { _ in self.note("cancel") { self.end() } }
		program.poll = { _ in self.lock.lock(); defer { self.lock.unlock() }; return self.receipt }
		program.destroy = { XCTAssertEqual($0, handle); return self.note("destroy") { self.givenBack } }
		return program
	}
	/// The child ends by itself.
	func exit() { lock.lock(); defer { lock.unlock() }; end() }
	func answer(_ change: (inout ergopti_owned_program_receipt) -> Void) { lock.lock(); defer { lock.unlock() }; change(&receipt) }
	private func end() {
		guard process > 0 else { return }
		OwnedRuntimeInstalledPeerFixture.end(process)
		process = 0
		held.forEach { Darwin.close($0) }
		held = []
		receipt.leader_exited = true
		receipt.retired = true
	}
}

final class OwnedRuntimeConsoleSessionTests: XCTestCase {
	typealias Console = OwnedRuntimeUserConsoleOwner
	private let token = OpaquePointer(bitPattern: 0x10)!
	private var fixture: OwnedRuntimeInstalledPeerFixture!
	/// What was open before a test that leaves a debt: the rest is closed once it ended.
	private var filesBeforeDebt: Set<Int32>?
	private var peer: OwnedRuntimeInstalledPeerOwner!
	private var configuration = Console.Configuration()
	private var session = Console.Session()
	private var child = ConsoleChild()
	private var root: URL!
	private var released = 0
	/// What the closures below answer; the worker thread reads them, so each write goes through the lock.
	private let lock = NSLock()
	private var configurationHolds = true
	private var person: (name: String, user: uid_t)? = ("someone", 501)

	override func setUpWithError() throws {
		fixture = try OwnedRuntimeInstalledPeerFixture()
		root = fixture.launcher.parent.appendingPathComponent("Configuration")
		try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
		answerWell()
	}
	override func tearDownWithError() throws {
		peer?.requestRetirement()
		try fixture.remove()
		filesBeforeDebt.map(closeFilesLeft)
	}
	private func answerWell() {
		released = 0
		child = ConsoleChild()
		answer { self.configurationHolds = true; self.person = ("someone", 501) }
		configuration.acquire = { self.token }
		configuration.route = { [root] _ in (getpid(), 501, root!.path) }
		configuration.capture = { _ in true }
		configuration.current = { _ in self.lock.lock(); defer { self.lock.unlock() }; return self.configurationHolds }
		configuration.release = { XCTAssertEqual($0, self.token); self.released += 1; return true }
		session.leader = { true }
		session.users = { (501, 501) }
		session.console = { self.lock.lock(); defer { self.lock.unlock() }; return self.person }
		session.account = { (user: $0, name: "someone", home: "/home/someone") }
	}
	private func answer(_ change: () -> Void) { lock.lock(); defer { lock.unlock() }; change() }
	private func start() throws -> Console? {
		try fixture.recognize(.console)
		peer = try XCTUnwrap(fixture.acquire())
		return Console.acquire(peer: peer, configuration: configuration, session: session, program: child.program())
	}
	private func until(_ name: String, line: UInt = #line, _ reached: () -> Bool) {
		let deadline = Date(timeIntervalSinceNow: 20)
		while !reached() && Date() < deadline { usleep(LauncherTimings.testFastPoll.microseconds) }
		XCTAssertTrue(reached(), name, line: line)
	}
	/// Everything the Console held is given back, the runtime too.
	private func assertNothingLeft(_ filesBefore: Int, line: UInt = #line) {
		guard let peer else { return XCTFail("no runtime was held", line: line) }
		peer.requestRetirement()
		XCTAssertTrue(peer.retired(), line: line)
		XCTAssertEqual(released, 1, line: line)
		XCTAssertEqual(openFileCount(), filesBefore, line: line)
	}

	func testTheConsoleRunsUntilItIsAskedToStop() throws {
		let filesBefore = openFileCount()
		let console = try XCTUnwrap(try start())
		XCTAssertFalse(console.current())
		XCTAssertFalse(console.retired())
		XCTAssertTrue(console.requestStart())
		XCTAssertFalse(console.requestStart(), "one start only")
		until("running") { console.current() }
		XCTAssertEqual(child.environment, ["PATH=/usr/bin:/bin:/usr/sbin:/sbin", "HOME=/home/someone", "USER=someone", "LOGNAME=someone",
										   "XDG_CONFIG_HOME=" + root.path])
		XCTAssertEqual(child.steps, ["prepare", "activate"])
		console.requestRetirement()
		XCTAssertFalse(console.current())
		until("ended") { console.retired() }
		XCTAssertNil(console.failure())
		XCTAssertEqual(child.steps, ["prepare", "activate", "cancel", "destroy"])
		XCTAssertFalse(console.requestStart())
		assertNothingLeft(filesBefore)
	}

	func testAConsoleNeverStartedIsGivenBackAtOnce() throws {
		let filesBefore = openFileCount()
		let console = try XCTUnwrap(try start())
		console.requestRetirement()
		XCTAssertTrue(console.retired())
		XCTAssertFalse(console.requestStart())
		console.requestRetirement()
		XCTAssertNil(console.failure())
		assertNothingLeft(filesBefore)
	}

	func testAFolderThatIsNotThisUsersIsRefused() throws {
		let filesBefore = openFileCount(), place = root.path
		let guards: [(String, () -> Void)] = [
			("no route", { self.configuration.route = { _ in nil } }),
			("another process", { self.configuration.route = { _ in (getpid() + 1, 501, place) } }),
			("another user", { self.configuration.route = { _ in (getpid(), 502, place) } }),
			("no path", { self.configuration.route = { _ in (getpid(), 501, nil) } }),
			("a relative path", { self.configuration.route = { _ in (getpid(), 501, "Configuration") } }),
			("a path over two lines", { self.configuration.route = { _ in (getpid(), 501, "/a\nb") } }),
			("a path with a return", { self.configuration.route = { _ in (getpid(), 501, "/a\rb") } }),
			("not captured", { self.configuration.capture = { _ in false } }),
		]
		for (name, breaking) in guards {
			answerWell()
			breaking()
			XCTAssertNil(try start(), name)
			assertNothingLeft(filesBefore)
		}
		answerWell()
		configuration.acquire = { nil }
		XCTAssertNil(try start())
		XCTAssertEqual(released, 0, "no token, nothing to give back")
		peer.requestRetirement()
		XCTAssertTrue(peer.retired())
		XCTAssertNil(Console.acquire(peer: peer, configuration: configuration, session: session, program: child.program()), "a runtime given back")
		XCTAssertEqual(openFileCount(), filesBefore)
	}

	func testAConfigurationNotGivenBackKeepsTheRuntime() throws {
		filesBeforeDebt = openDescriptors()
		configuration.release = { _ in self.released += 1; return false }
		let console = try XCTUnwrap(try start())
		console.requestRetirement()
		XCTAssertFalse(console.retired())
		XCTAssertEqual(console.failure(), .cleanup)
		console.requestRetirement()
		XCTAssertFalse(console.requestStart())
		XCTAssertEqual(released, 1, "never tried twice")
		peer.requestRetirement()
		XCTAssertFalse(peer.retired(), "the runtime stays held")
	}

	func testAChangedConfigurationIsNotStarted() throws {
		let console = try XCTUnwrap(try start())
		answer { configurationHolds = false }
		XCTAssertFalse(console.requestStart())
		answer { configurationHolds = true }
		XCTAssertTrue(console.requestStart(), "a refused start can be asked again")
		console.requestRetirement()
		until("ended") { console.retired() }
	}

	/// The first failure of a start that these answers must refuse; nothing may have run.
	private func refusedStart(line: UInt = #line, _ breaking: () -> Void) throws -> Console.Failure? {
		let filesBefore = openFileCount()
		answerWell()
		breaking()
		let console = try XCTUnwrap(try start(), line: line)
		XCTAssertTrue(console.requestStart(), line: line)
		until("ended", line: line) { console.retired() }
		XCTAssertFalse(console.current(), line: line)
		XCTAssertFalse(child.steps.contains("activate"), "nothing ran", line: line)
		assertNothingLeft(filesBefore, line: line)
		return console.failure()
	}

	func testOnlyTheUsersOwnSessionMayStartIt() throws {
		let guards: [(String, () -> Void)] = [
			("not a session leader", { self.session.leader = { false } }),
			("nobody at the screen", { self.person = nil }),
			("the login window", { self.person = ("loginwindow", 501) }),
			("somebody else at the screen", { self.person = ("another", 502) }),
			("another effective user", { self.session.users = { (501, 0) } }),
			("no account", { self.session.account = { _ in nil } }),
			("another account", { self.session.account = { (user: $0 + 1, name: "someone", home: "/home/someone") } }),
			("a relative home", { self.session.account = { (user: $0, name: "someone", home: "home") } }),
			("a home over two lines", { self.session.account = { (user: $0, name: "someone", home: "/a\nPATH=/b") } }),
			("a nameless account", { self.session.account = { (user: $0, name: "", home: "/home/someone") } }),
			("a name with an equals sign", { self.session.account = { (user: $0, name: "a=b", home: "/home/someone") } }),
			("a name over two lines", { self.session.account = { (user: $0, name: "a\rb", home: "/home/someone") } }),
		]
		for (name, breaking) in guards { XCTAssertEqual(try refusedStart(breaking), .admission, name) }
	}

	func testRootIsNeverThePersonAtTheScreen() throws {
		XCTAssertEqual(try refusedStart {
			self.configuration.route = { [root] _ in (getpid(), 0, root!.path) }
			self.session.users = { (0, 0) }
			self.person = ("root", 0)
		}, .admission)
	}

	func testAChildTheSystemRefusedIsASpawnFailure() throws {
		XCTAssertEqual(try refusedStart { self.child.spawns = false; self.child.status = ENOENT }, .spawn)
		XCTAssertEqual(child.steps, ["prepare"])
		XCTAssertEqual(try refusedStart { self.child.status = EACCES }, .spawn)
		XCTAssertEqual(child.steps, ["prepare", "cancel", "destroy"], "a child left by a refused start is ended")
	}

	func testAnythingLostBeforeTheChildIsLetGoKeepsItSuspended() throws {
		let losses: [(String, Console.Failure?, () -> Void)] = [
			("the signer", .guest, { self.fixture.guestLeaf = Data("another signer".utf8) }),
			("the person at the screen", .guest, { self.answer { self.person = nil } }),
			("the configuration", nil, { self.answer { self.configurationHolds = false } }),
		]
		for (name, failure, loss) in losses {
			XCTAssertEqual(try refusedStart { self.child.during["prepare"] = loss }, failure, name)
			XCTAssertEqual(child.steps, ["prepare", "cancel", "destroy"], name)
		}
	}

	func testAConfigurationLostBeforeThePreparationStartsNothing() throws {
		XCTAssertEqual(try refusedStart {
			let account = self.session.account
			self.session.account = { self.answer { self.configurationHolds = false }; return account($0) }
		}, .admission)
		XCTAssertEqual(child.steps, [])
	}

	func testAStopAskedMeanwhileEndsTheChild() throws {
		for step in ["prepare", "activate"] {
			let filesBefore = openFileCount()
			answerWell()
			let console = try XCTUnwrap(try start())
			child.during[step] = { console.requestRetirement() }
			XCTAssertTrue(console.requestStart())
			until("ended") { console.retired() }
			XCTAssertNil(console.failure(), "asked for, not a failure")
			XCTAssertEqual(child.steps, (step == "prepare" ? ["prepare"] : ["prepare", "activate"]) + ["cancel", "destroy"])
			assertNothingLeft(filesBefore)
		}
	}

	func testARefusedActivationIsAProcessFailure() throws {
		let refusals: [(inout ergopti_owned_program_receipt) -> Void] = [{ $0.active = false }, { $0.cancelled = true }, { $0.error_code = EINVAL }]
		for (index, refusal) in refusals.enumerated() {
			let filesBefore = openFileCount()
			answerWell()
			child.refusal = refusal
			let console = try XCTUnwrap(try start())
			XCTAssertTrue(console.requestStart())
			until("ended") { console.retired() }
			XCTAssertEqual(console.failure(), .process, "answer \(index)")
			XCTAssertEqual(child.steps, ["prepare", "activate", "cancel", "destroy"])
			assertNothingLeft(filesBefore)
		}
	}

	/// A Console already running, which `change` then disturbs.
	private func disturbed(line: UInt = #line, _ change: (Console) throws -> Void) throws -> Console {
		answerWell()
		let console = try XCTUnwrap(try start(), line: line)
		XCTAssertTrue(console.requestStart(), line: line)
		until("running", line: line) { console.current() }
		try change(console)
		return console
	}

	func testAConsoleThatEndsByItselfIsAFailure() throws {
		let filesBefore = openFileCount()
		let console = try disturbed { _ in child.exit() }
		XCTAssertFalse(console.current())
		until("ended") { console.retired() }
		XCTAssertNotNil(console.failure())
		assertNothingLeft(filesBefore)
	}

	func testAnythingLostWhileItRunsEndsIt() throws {
		let changes: [(String, Console.Failure?, () -> Void)] = [
			("the person at the screen", nil, { self.answer { self.person = ("another", 502) } }),
			("the configuration", nil, { self.answer { self.configurationHolds = false } }),
			("the signer", .guest, { self.fixture.guestLeaf = Data("another signer".utf8) }),
			("the kernel's answer", .process, { self.child.answer { $0.error_code = ESRCH } }),
		]
		for (name, failure, change) in changes {
			let filesBefore = openFileCount()
			let console = try disturbed { _ in change() }
			until(name) { console.retired() }
			XCTAssertEqual(console.failure(), failure, name)
			XCTAssertEqual(child.steps, ["prepare", "activate", "cancel", "destroy"], name)
			assertNothingLeft(filesBefore)
		}
	}

	func testAnExitedLeaderIsAFailureEvenBeforeItsGroupEnds() throws {
		let console = try disturbed { _ in child.answer { $0.leader_exited = true } }
		until("noticed") { console.failure() == .process }
		XCTAssertFalse(console.retired(), "the rest of its group still runs")
		console.requestRetirement()
		until("ended") { console.retired() }
	}

	func testItsEndWaitsForBothOfItsOutputs() throws {
		for index in 0...1 {
			var writer: Int32 = -1
			let console = try disturbed { console in
				writer = fcntl(try XCTUnwrap(child.outputs.dropFirst(index).first), F_DUPFD_CLOEXEC, 3)
				console.requestRetirement()
			}
			until("cancelled") { child.steps.contains("cancel") }
			for _ in 1...3 { usleep(LauncherTimings.ownedRuntimeConsolePoll.microseconds) }
			XCTAssertFalse(console.retired(), "output \(index) is still open")
			XCTAssertFalse(child.steps.contains("destroy"))
			XCTAssertEqual(Darwin.close(writer), 0)
			until("ended") { console.retired() }
			peer.requestRetirement()
		}
	}

	func testAChildNotGivenBackIsADebtThatKeepsTheRuntime() throws {
		filesBeforeDebt = openDescriptors()
		let console = try disturbed { console in
			child.givenBack = false
			console.requestRetirement()
		}
		until("noticed") { console.failure() == .cleanup }
		XCTAssertFalse(console.retired())
		XCTAssertEqual(released, 0, "the configuration stays held too")
		peer.requestRetirement()
		XCTAssertFalse(peer.retired())
	}

	func testMoreOutputThanAPipeHoldsNeverBlocksIt() throws {
		let console = try disturbed { _ in }
		let bytes = [UInt8](repeating: 65, count: 100_000)
		for output in child.outputs {
			var sent = 0
			while sent < bytes.count {
				let count = bytes.withUnsafeBytes { Darwin.write(output, $0.baseAddress! + sent, bytes.count - sent) }
				guard count > 0 else { return XCTFail("errno \(errno)") }
				sent += count
			}
		}
		XCTAssertTrue(console.current())
		console.requestRetirement()
		until("ended") { console.retired() }
	}

	func testThisUsersAccountIsReadFromTheSystem() throws {
		let account = try XCTUnwrap(Console.Session().account(getuid()))
		XCTAssertEqual(account.user, getuid())
		XCTAssertEqual(account.name, NSUserName())
		XCTAssertEqual(account.home, String(cString: try XCTUnwrap(getpwuid(getuid())).pointee.pw_dir))
		XCTAssertNil(Console.Session().account(4_000_000_000))
	}
}
#endif
