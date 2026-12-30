// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeConsoleRepeatedLookTests.swift

// ==============================================================================
// MODULE: Owned Runtime Console Repeated Look Tests
// DESCRIPTION:
// The looks taken again just before the Console is prepared and let go, what a
// running Console answers once something is lost but before its child has ended,
// and the custody of its streams and of its owner. The child is a process of the
// test; the session, the token and the native owner are the test's word.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeConsoleRepeatedLookTests: XCTestCase {
	private typealias Console = OwnedRuntimeUserConsoleOwner
	private let token = OpaquePointer(bitPattern: 0x10)!, handle = OpaquePointer(bitPattern: 0x20)!
	private var fixture: OwnedRuntimeInstalledPeerFixture!
	/// What was open before a test that leaves a debt: the rest is closed once it ended.
	private var filesBeforeDebt: Set<Int32>?
	private var peer: OwnedRuntimeInstalledPeerOwner!
	private var configuration = Console.Configuration()
	private var session = Console.Session()
	private var program = Console.Program()

	/// What the closures answer, read by the worker thread: every access goes through the lock.
	private let lock = NSLock()
	private var process: pid_t = 0, held: [Int32] = [], receipt = ergopti_owned_program_receipt()
	private var steps: [String] = [], counts: [String: Int] = [:]
	private var configurationHolds = true, person = true, obeys = true, givenBack = true, status: Int32 = 0
	private var hooks: [String: () -> Void] = [:]

	private func locked<T>(_ body: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return body() }
	/// Notes a call and runs what the test planned for it, once.
	private func note(_ call: String) {
		let hook: (() -> Void)? = locked {
			counts[call, default: 0] += 1
			return hooks.removeValue(forKey: call)
		}
		hook?()
	}
	private func end() {
		locked {
			guard process > 0 else { return }
			OwnedRuntimeInstalledPeerFixture.end(process)
			process = 0
			held.forEach { _ = close($0) }
			held = []
			receipt.leader_exited = true
			receipt.retired = true
		}
	}

	override func setUpWithError() throws {
		fixture = try OwnedRuntimeInstalledPeerFixture()
		configuration.acquire = { self.token }
		let root = fixture.launcher.parent.path
		configuration.route = { _ in (getpid(), 501, root) }
		configuration.capture = { _ in true }
		configuration.current = { _ in self.note("configuration"); return self.locked { self.configurationHolds } }
		configuration.release = { _ in self.note("release"); return true }
		session.leader = { self.note("leader"); return true }
		session.users = { (501, 501) }
		session.console = { self.note("console"); return self.locked { self.person } ? (name: "someone", user: 501) : nil }
		session.account = { self.note("account"); return (user: $0, name: "someone", home: "/home/someone") }
		program.prepare = { _, _, streams in
			self.locked { self.steps.append("prepare"); self.held = streams.dropFirst().map { fcntl($0, F_DUPFD_CLOEXEC, 3) } }
			let child = (try? OwnedRuntimeInstalledPeerFixture.child()) ?? 0
			self.locked { self.process = child }
			self.note("prepare " + streams.map { String(fcntl($0, F_GETFL) & O_ACCMODE) }.joined())
			self.note("prepared")
			return (self.status, self.handle)
		}
		program.identity = { _ in
			let observed = ergopti_owned_program_observe(self.locked { self.process })
			self.note("identity")
			return observed
		}
		program.activate = { _ in
			self.locked { self.steps.append("activate") }
			self.note("activate")
			var answer = ergopti_owned_program_receipt()
			answer.active = true
			return answer
		}
		program.cancel = { _ in self.locked { self.steps.append("cancel") }; if self.locked({ self.obeys }) { self.end() } }
		program.poll = { _ in self.note("poll"); return self.locked { self.receipt } }
		program.destroy = { _ in self.locked { self.steps.append("destroy"); return self.givenBack } }
	}
	override func tearDownWithError() throws {
		locked { obeys = true }
		peer?.requestRetirement()
		end()
		try fixture.remove()
		filesBeforeDebt.map(closeFilesLeft)
	}

	private func start() throws -> Console {
		try fixture.recognize(.console)
		peer = try XCTUnwrap(fixture.acquire())
		return try XCTUnwrap(Console.acquire(peer: peer, configuration: configuration, session: session, program: program))
	}
	private func until(_ name: String, line: UInt = #line, _ reached: () -> Bool) {
		let deadline = Date(timeIntervalSinceNow: 20)
		while !reached() && Date() < deadline { usleep(LauncherTimings.testFastPoll.microseconds) }
		XCTAssertTrue(reached(), name, line: line)
	}
	private func running(line: UInt = #line) throws -> Console {
		let console = try start()
		XCTAssertTrue(console.requestStart(), line: line)
		until("running", line: line) { console.current() }
		return console
	}
	private func finish(_ console: Console) {
		console.requestRetirement()
		locked { obeys = true }
		end()
		until("ended") { console.retired() }
	}
	private var done: [String] { locked { steps } }
	private func times(_ call: String) -> Int { locked { counts[call] ?? 0 } }

	func testAStartLooksAtTheConfigurationOnBothSidesOfTheRuntime() throws {
		var questions = 0
		let certificate = fixture.installation.surroundings.system.certificate
		fixture.installation.surroundings.system.certificate = { [unowned self] in locked { questions += 1 }; return certificate($0) }
		try fixture.recognize(.console)
		peer = try XCTUnwrap(fixture.acquire())
		func asked(_ body: () throws -> Void) rethrows -> Int { let before = questions; try body(); return questions - before }
		let look = asked { XCTAssertTrue(peer.current()) }
		let pinning = asked { peer.acquireConsoleImage()?.requestRetirement() }
		var console: Console?
		let acquiring = asked { console = Console.acquire(peer: peer, configuration: configuration, session: session, program: program) }
		XCTAssertEqual(acquiring, 3 * look + pinning, "the runtime before and after the pin, the pinned program once")
		let owner = try XCTUnwrap(console)
		locked { configurationHolds = false }
		XCTAssertFalse(owner.requestStart())
		locked { configurationHolds = true; counts = [:] }
		// The worker waits at its first question, so that only the caller's looks are counted.
		let gate = DispatchSemaphore(value: 0), reached = DispatchSemaphore(value: 0)
		locked { hooks["leader"] = { reached.signal(); _ = gate.wait(timeout: .now() + 20) } }
		let started = asked { XCTAssertTrue(owner.requestStart()); _ = reached.wait(timeout: .now() + 20) }
		XCTAssertEqual(started, 2 * look, "the runtime and the pinned program")
		XCTAssertEqual(times("configuration"), 2, "again after the foreign looks")
		gate.signal()
		until("running") { owner.current() }
		finish(owner)
	}

	func testAConfigurationLostAsTheStartBeginsAsksNothingOfTheAccount() throws {
		let console = try start()
		locked { hooks["leader"] = { self.locked { self.configurationHolds = false } } }
		XCTAssertTrue(console.requestStart())
		until("ended") { console.retired() }
		XCTAssertEqual(times("account"), 0)
		XCTAssertEqual(done, [])
	}

	func testAStopAskedBeforeThePreparationStartsNothing() throws {
		let console = try start()
		locked { hooks["account"] = { console.requestRetirement() } }
		XCTAssertTrue(console.requestStart())
		until("ended") { console.retired() }
		XCTAssertEqual(done, [])
	}

	/// The child's three ends are the right ones, and the launcher keeps none of them once it has them.
	func testTheChildReadsOneStreamAndWritesTwo() throws {
		var passed: [Int32] = [], open: [Bool] = []
		let prepare = program.prepare
		program.prepare = { image, environment, streams in passed = streams; return prepare(image, environment, streams) }
		locked { hooks["activate"] = { open = passed.map { fcntl($0, F_GETFD) != -1 } } }
		let console = try running()
		XCTAssertEqual(times("prepare \(O_RDONLY)\(O_WRONLY)\(O_WRONLY)"), 1)
		XCTAssertEqual(open, [false, false, false])
		finish(console)
	}

	/// The `look`-th look at the configuration after the child's identity answers no, and only that one.
	private func loseConfiguration(atLook look: Int) {
		var left = look
		configuration.current = { _ in
			self.locked {
				guard self.counts["identity"] != nil, left > 0 else { return true }
				left -= 1
				return left != 0
			}
		}
	}

	func testAConfigurationLostForOneLookKeepsTheChildSuspended() throws {
		for look in 1...2 {
			counts = [:]; steps = []; receipt = ergopti_owned_program_receipt()
			loseConfiguration(atLook: look)
			let console = try start()
			XCTAssertTrue(console.requestStart())
			until("ended at look \(look)") { console.retired() }
			XCTAssertEqual(done, ["prepare", "cancel", "destroy"], "look \(look)")
			peer.requestRetirement()
		}
	}

	func testNobodyAtTheScreenForOneLookKeepsTheChildSuspended() throws {
		locked { hooks["identity"] = { self.locked { self.hooks["console"] = { self.locked { self.person = false } } } } }
		let console = try start()
		locked { hooks["configuration"] = nil }
		program.poll = { _ in self.locked { self.person = true; return self.receipt } }
		let again = try XCTUnwrap(Console.acquire(peer: peer, configuration: configuration, session: session, program: program))
		console.requestRetirement()
		XCTAssertTrue(again.requestStart())
		until("ended") { again.retired() }
		XCTAssertEqual(again.failure(), .guest)
		XCTAssertEqual(done, ["prepare", "cancel", "destroy"])
	}

	func testAStopAskedAtTheLastLookKeepsTheChildSuspended() throws {
		let console = try start()
		locked { hooks["identity"] = { self.locked { self.hooks["console"] = { console.requestRetirement() } } } }
		XCTAssertTrue(console.requestStart())
		until("ended") { console.retired() }
		XCTAssertEqual(done, ["prepare", "cancel", "destroy"])
	}

	func testARunningConsoleStopsBeingCurrentBeforeItsChildEnds() throws {
		let losses: [(String, (Console) -> Void, () -> Void)] = [
			("a stop", { $0.requestRetirement() }, {}),
			("the person", { _ in self.locked { self.person = false } }, { self.locked { self.person = true } }),
			("the configuration", { _ in self.locked { self.configurationHolds = false } }, { self.locked { self.configurationHolds = true } }),
		]
		for (name, lose, restore) in losses {
			steps = []; receipt = ergopti_owned_program_receipt()
			locked { obeys = false }
			let console = try running()
			lose(console)
			XCTAssertFalse(console.current(), name)
			XCTAssertFalse(console.retired(), "\(name): its child still runs")
			restore()
			finish(console)
			peer.requestRetirement()
		}
	}

	/// An unfinished install ends the Console on the runtime's own account: its child is not blamed.
	func testAnInstallThatBeginsEndsTheConsoleWithoutBlamingItsChild() throws {
		let console = try running()
		let journal = fixture.locks.appendingPathComponent(".runtime-install-journal")
		try Data().write(to: journal)
		until("ended") { console.retired() }
		XCTAssertNil(console.failure())
		try FileManager.default.removeItem(at: journal)
	}

	/// The install may begin while the child's signature is being read: that look then fails for the runtime's sake.
	func testAnInstallThatBeginsDuringTheLookAtTheChildDoesNotBlameIt() throws {
		let journal = fixture.locks.appendingPathComponent(".runtime-install-journal")
		let guest = fixture.installation.guest
		var installing = false
		fixture.installation.guest = { [unowned self] child in
			if locked({ installing }) { try? Data().write(to: journal) }
			return guest(child)
		}
		let console = try running()
		locked { installing = true }
		until("ended") { console.retired() }
		XCTAssertNil(console.failure())
		try FileManager.default.removeItem(at: journal)
	}

	func testTheFirstFailureIsTheOneReported() throws {
		let console = try running()
		locked { hooks["console"] = {
			self.fixture.guestLeaf = Data("another signer".utf8)
			self.locked { self.receipt.error_code = ESRCH }
		} }
		until("ended") { console.retired() }
		XCTAssertEqual(console.failure(), .guest)
	}

	func testARefusedSpawnStaysTheCauseOfAChildNotGivenBack() throws {
		filesBeforeDebt = openDescriptors()
		status = EACCES; givenBack = false
		let files = openFileCount()
		let console = try start()
		let held = openFileCount()
		XCTAssertGreaterThan(held, files)
		XCTAssertTrue(console.requestStart())
		until("given up") { self.done.contains("destroy") && openFileCount() == held }
		XCTAssertEqual(console.failure(), .spawn)
		XCTAssertFalse(console.retired())
	}

	func testStreamsThatCannotBeMadeAreAStreamFailure() throws {
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
		let console = try start()
		locked {
			hooks["account"] = {
				let next = dup(STDIN_FILENO)
				close(next)
				var tight = former
				tight.rlim_cur = rlim_t(next + 1)
				setrlimit(RLIMIT_NOFILE, &tight)
			}
			hooks["release"] = { var all = former; setrlimit(RLIMIT_NOFILE, &all) }
		}
		defer { setrlimit(RLIMIT_NOFILE, &former) }
		XCTAssertTrue(console.requestStart())
		until("ended") { console.retired() }
		XCTAssertEqual(console.failure(), .stream)
		XCTAssertEqual(done, [])
	}

	func testAStreamThatCannotBeClosedIsADebt() throws {
		filesBeforeDebt = openDescriptors()
		let console = try start()
		var passed: [Int32] = []
		let prepare = program.prepare
		program.prepare = { image, environment, streams in passed = streams; return prepare(image, environment, streams) }
		let other = try XCTUnwrap(Console.acquire(peer: peer, configuration: configuration, session: session, program: program))
		console.requestRetirement()
		locked { hooks["prepared"] = { close(passed[0]) } }
		XCTAssertTrue(other.requestStart())
		until("noticed") { other.failure() == .cleanup }
		XCTAssertFalse(other.retired())
		XCTAssertEqual(done, ["prepare", "cancel", "destroy"], "never let go")
	}

	/// The launcher's reading ends: the two new pipes it does not block on, the output's first.
	private func readingEnds(besides before: Set<Int32>) -> [Int32] {
		openDescriptors().subtracting(before).sorted().filter { number in
			var value = stat()
			let flags = fcntl(number, F_GETFL)
			return fstat(number, &value) == 0 && value.st_mode & mode_t(S_IFMT) == mode_t(S_IFIFO)
				&& flags & O_ACCMODE == O_RDONLY && flags & O_NONBLOCK != 0
		}
	}

	/// What cannot be read is not an ended output: the child is canceled and the end waits for it.
	func testAnOutputThatCannotBeReadEndsTheConsole() throws {
		for index in 0...1 {
			steps = []; receipt = ergopti_owned_program_receipt()
			let before = openDescriptors()
			var broken: Int32 = -1
			locked { hooks["activate"] = {
				let ends = self.readingEnds(besides: before)
				XCTAssertEqual(ends.count, 2)
				guard ends.count == 2 else { return }
				broken = ends[index]
				let folder = open(self.fixture.locks.path, O_RDONLY)
				dup2(folder, broken)
				close(folder)
			} }
			let console = try start()
			XCTAssertTrue(console.requestStart())
			until("canceled \(index)") { self.done.contains("cancel") && console.failure() != nil }
			XCTAssertEqual(console.failure(), .stream, "output \(index)")
			XCTAssertFalse(console.retired())
			let ended = open("/dev/null", O_RDONLY)
			XCTAssertEqual(dup2(ended, broken), broken)
			close(ended)
			until("ended \(index)") { console.retired() }
			peer.requestRetirement()
		}
	}

	func testAnOutputThatAlreadyEndedStaysEnded() throws {
		var refused = false
		let ends = try XCTUnwrap(Console.fixturePipe(closeRefused: &refused))
		defer { close(ends[0]) }
		close(ends[1])
		var eof = false
		XCTAssertTrue(Console.fixtureDrain(ends[0], eof: &eof))
		XCTAssertTrue(Console.fixtureDrain(ends[0], eof: &eof))
		XCTAssertTrue(eof)
	}

	private func leaseNumber(_ console: Console) throws -> Int32 {
		let image = try XCTUnwrap(Mirror(reflecting: console).children.first { $0.label == "image" }?.value)
		return try XCTUnwrap(Mirror(reflecting: image).superclassMirror?.children.first { $0.label == "descriptor" }?.value as? Int32)
	}

	func testARetiredConsoleStaysRetired() throws {
		let console = try start()
		console.requestRetirement()
		console.requestRetirement()
		XCTAssertTrue(console.retired())
	}

	func testAProgramThatCannotBeClosedIsADebt() throws {
		let files = openDescriptors()
		let console = try start()
		XCTAssertEqual(close(try leaseNumber(console)), 0)
		console.requestRetirement()
		XCTAssertFalse(console.retired())
		XCTAssertEqual(console.failure(), .cleanup)
		// The refused owners keep their lock for good: the test alone gives back what they hold.
		peer.requestRetirement()
		for left in openDescriptors().subtracting(files) { close(left) }
	}

	func testTheSessionAskedAboutIsThisProcesssOwn() {
		XCTAssertEqual(Console.Session().leader(), getsid(0) == getpid())
	}

	func testAnOwnerIsKeptUntilItWasRetired() throws {
		weak var kept: Console?
		do { kept = try start() }
		XCTAssertNotNil(kept, "what it holds is not given back by forgetting it")
		kept?.requestRetirement()
		XCTAssertNil(kept)
	}
}
#endif
