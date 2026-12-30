// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstalledPeerTurnsTests.swift

// ==============================================================================
// MODULE: Owned Runtime Installed Peer Turns Tests
// DESCRIPTION:
// The installed runtime and its two programs asked by several threads at once:
// each one waits for the look under way, and nothing is closed or answered under
// it. Then answers that change between two looks of one single request, and
// descriptors that are taken away while a program is being opened.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstalledPeerTurnsTests: XCTestCase {
	private typealias Peer = OwnedRuntimeInstalledPeerOwner
	private var fixture: OwnedRuntimeInstalledPeerFixture!
	private let turn = NSLock()
	/// Runs once, inside the next question about the launcher's own name: one is asked in the middle of each look.
	private var inTheLook: (() -> Void)?
	private var askedBySecond = 0

	override func setUpWithError() throws {
		fixture = try OwnedRuntimeInstalledPeerFixture()
		let certificate = fixture.installation.surroundings.system.certificate
		fixture.installation.surroundings.system.certificate = { [unowned self] fields in
			if Thread.current.name == "second" { turn.lock(); askedBySecond += 1; turn.unlock() }
			return certificate(fields)
		}
		let name = fixture.installation.surroundings.identifier
		fixture.installation.surroundings.identifier = { [unowned self] in
			turn.lock(); let action = inTheLook; inTheLook = nil; turn.unlock()
			action?()
			return name()
		}
	}
	override func tearDownWithError() throws {
		inTheLook = nil
		fixture?.installation = .init()
		try fixture?.remove(); fixture = nil
	}
	private func during(_ action: @escaping () -> Void) { turn.lock(); inTheLook = action; askedBySecond = 0; turn.unlock() }
	private func end(_ peer: Peer) { peer.requestRetirement(); XCTAssertTrue(peer.retired()) }

	/// What a second call had already done while the first look was still under way.
	private struct Meanwhile: Equatable { var asked = 0, closed = 0, answered = false }
	/// Holds a first look in its middle, makes the other calls one after the other, each from its own thread, then
	/// lets the look end and waits for them all.
	/// - Returns: What the last of these calls had done before the look was over.
	private func whileALookIsUnderWay(_ peer: Peer, _ calls: (() -> Void)...) -> Meanwhile {
		let reached = DispatchSemaphore(value: 0), go = DispatchSemaphore(value: 0), over = DispatchSemaphore(value: 0)
		during { reached.signal(); go.wait() }
		Thread.detachNewThread { XCTAssertTrue(peer.current(), "the first look finds everything in order"); over.signal() }
		reached.wait()
		var seen = Meanwhile(), answered = false
		for (index, call) in calls.enumerated() {
			let files = steadyOpenFileCount(), last = index == calls.count - 1, started = DispatchSemaphore(value: 0)
			Thread.detachNewThread { [turn] in
				if last { Thread.current.name = "second" }
				started.signal()
				call()
				if last { turn.lock(); answered = true; turn.unlock() }
				over.signal()
			}
			started.wait()
			usleep(LauncherTimings.testLateRelaunchSettle.microseconds)
			turn.lock(); seen = Meanwhile(asked: askedBySecond, closed: files - openFileCount(), answered: answered); turn.unlock()
		}
		go.signal()
		for _ in 0...calls.count { over.wait() }
		return seen
	}
	private static func inherited(_ lease: Peer.ImageLease) -> OwnedRuntimeInstallFailure? {
		var actions: posix_spawn_file_actions_t?
		XCTAssertEqual(posix_spawn_file_actions_init(&actions), 0)
		defer { posix_spawn_file_actions_destroy(&actions) }
		do { try lease.installLifecycleInheritance(actions: &actions); return nil } catch { return error as? OwnedRuntimeInstallFailure }
	}
	/// An observation of this very process, which nobody certified as an installed program.
	private func ownBirth() -> ergopti_owned_program_observation { ergopti_owned_program_observe(getpid()) }

	func testEveryQuestionWaitsForTheLookUnderWay() throws {
		let peer = try XCTUnwrap(fixture.acquire())
		let lease = try XCTUnwrap(peer.acquireConsoleImage()), birth = ownBirth()
		let questions: [(String, () -> Void)] = [
			("the runtime", { XCTAssertTrue(peer.current()) }), ("its end", { XCTAssertFalse(peer.retired()) }),
			("a program", { peer.acquireCLIImage()?.requestRetirement() }), ("a leased program", { XCTAssertTrue(lease.current()) }),
			("a running copy", { _ = lease.guestCurrent(birth) }), ("what a child inherits", { XCTAssertNil(Self.inherited(lease)) }),
		]
		for (name, question) in questions { XCTAssertEqual(whileALookIsUnderWay(peer, question), Meanwhile(), name) }
		lease.requestRetirement()
		end(peer)
	}

	func testNothingIsGivenBackUnderALook() throws {
		var peer = try XCTUnwrap(fixture.acquire())
		XCTAssertEqual(whileALookIsUnderWay(peer) { peer.requestRetirement() }, Meanwhile())
		XCTAssertTrue(peer.retired())
		peer = try XCTUnwrap(fixture.acquire())
		let lease = try XCTUnwrap(peer.acquireCLIImage())
		// The program's own file is closed at once; the runtime counts it out only after the look.
		XCTAssertEqual(whileALookIsUnderWay(peer) { lease.requestRetirement() }, Meanwhile(asked: 0, closed: 1, answered: false))
		XCTAssertTrue(lease.retired())
		end(peer)
	}

	/// A lease that is ending answers nobody before it has ended.
	func testALeaseBeingGivenBackIsNotAnsweredFor() throws {
		let birth = ownBirth()
		let questions: [(String, (Peer.ImageLease) -> Void)] = [
			("current", { XCTAssertFalse($0.current()) }), ("a running copy", { XCTAssertFalse($0.guestCurrent(birth)) }),
			("what a child inherits", { XCTAssertEqual(Self.inherited($0), .cleanupPending) }), ("its end", { XCTAssertTrue($0.retired()) }),
			("its end asked again", { $0.requestRetirement() }),
		]
		for (name, question) in questions {
			let peer = try XCTUnwrap(fixture.acquire())
			let lease = try XCTUnwrap(peer.acquireConsoleImage())
			XCTAssertEqual(whileALookIsUnderWay(peer, { lease.requestRetirement() }, { question(lease) }), Meanwhile(), name)
			end(peer)
		}
	}

	/// Holds one call at the point where it asks something of the system, and asks the runtime from another thread.
	/// - Returns: Whether the other thread was answered before the call was over.
	private func answeredDuring(_ peer: Peer, arm: (@escaping () -> Void) -> Void, _ call: @escaping () -> Void) -> Bool {
		let reached = DispatchSemaphore(value: 0), go = DispatchSemaphore(value: 0), over = DispatchSemaphore(value: 0)
		let started = DispatchSemaphore(value: 0), answered = DispatchSemaphore(value: 0)
		arm { reached.signal(); go.wait() }
		Thread.detachNewThread { call(); over.signal() }
		reached.wait()
		Thread.detachNewThread { started.signal(); XCTAssertFalse(peer.retired()); answered.signal() }
		started.wait()
		let early = answered.wait(timeout: .now() + .milliseconds(150)) == .success
		go.signal(); over.wait()
		if !early { answered.wait() }
		return early
	}

	/// The program is looked at before and after its running copy: nobody changes the runtime in between.
	func testTheRuntimeIsHeldWhileARunningCopyIsRecognized() throws {
		try fixture.recognize(.console)
		let guest = fixture.installation.guest
		var pause: (() -> Void)?
		fixture.installation.guest = { process in pause?(); return guest(process) }
		let child = try OwnedRuntimeInstalledPeerFixture.child()
		defer { OwnedRuntimeInstalledPeerFixture.end(child) }
		let peer = try XCTUnwrap(fixture.acquire()), lease = try XCTUnwrap(peer.acquireConsoleImage())
		XCTAssertFalse(answeredDuring(peer, arm: { pause = $0 }) { XCTAssertTrue(lease.guestCurrent(ergopti_owned_program_observe(child))) })
		lease.requestRetirement()
		end(peer)
	}

	/// The program is looked at, then the lock is lent to the child: nobody ends the runtime in between.
	func testTheRuntimeIsHeldWhileItsLockIsLentToAChild() throws {
		let launcher = try OwnedRuntimePublisherFixture()
		defer { XCTAssertNoThrow(try launcher.remove()) }
		var pause: (() -> Void)?, asked = 0, pauseAt = Int.max, code: SecStaticCode?
		var site = OwnedRuntimeHelperSite(surroundings: launcher.surroundings())
		site.surroundings.system.certificate = { [leaf = launcher.leaf] _ in asked += 1; if asked == pauseAt { pause?() }; return leaf }
		site.publisher = { [here = site.surroundings] in try? OwnedRuntimePublisherIdentity.acquireLauncher(in: here).get() }
		site.support = fixture.locks; site.protected = false
		XCTAssertEqual(SecStaticCodeCreateWithPath(URL(fileURLWithPath: "/bin/sh") as CFURL, [], &code), errSecSuccess)
		var installed = OwnedRuntimeInstalledPublisher.Installation()
		installed.runtime = fixture.runtime; installed.protected = false
		installed.code = { [code] _ in code }
		installed.leaf = { [leaf = launcher.leaf] _ in leaf }
		installed.validate = { _, _ in }
		XCTAssertTrue(try OwnedRuntimeServiceLifecycleLock.fixtureAcquire(parent: fixture.locks, exclusive: true, create: true).retire())
		fixture.installation.lifecycle = { [site] in OwnedRuntimeServiceLifecycleLock.acquireShared(site, installed: { OwnedRuntimeInstalledPublisher.acquire(installed) }) }
		let peer = try XCTUnwrap(fixture.acquire()), lease = try XCTUnwrap(peer.acquireCLIImage())
		asked = 0
		XCTAssertNil(Self.inherited(lease))
		// The last question of the call is the lock's own, asked once the program was looked at.
		pauseAt = asked; asked = 0
		XCTAssertFalse(answeredDuring(peer, arm: { pause = $0 }) { XCTAssertNil(Self.inherited(lease)) })
		lease.requestRetirement()
		end(peer)
	}

	/// The launcher's user and bundle are looked at before its signature: a first answer that is wrong is enough.
	func testAFirstAnswerThatIsWrongEndsTheRequest() throws {
		let good = fixture.installation
		var asked = 0
		fixture.installation.surroundings.users = { asked += 1; return asked == 1 ? (0, 0) : good.surroundings.users() }
		XCTAssertNil(fixture.acquire(), "root, then the user")
		XCTAssertGreaterThan(asked, 0)
		fixture.installation = good
		asked = 0
		fixture.installation.surroundings.bundle = { asked += 1; return asked == 1 ? URL(fileURLWithPath: "/a/Launcher") : good.surroundings.bundle() }
		XCTAssertNil(fixture.acquire(), "a plain folder, then the application")
		XCTAssertGreaterThan(asked, 0)
		fixture.installation = good
		end(try XCTUnwrap(fixture.acquire()))
	}

	func testALauncherUnderAnotherNameHoldsNothingAnyMore() throws {
		var name: String? = Identifiers.BundleIds.launcher
		fixture.installation.surroundings.identifier = { name }
		let peer = try XCTUnwrap(fixture.acquire())
		XCTAssertTrue(peer.current())
		for other in [nil, Identifiers.BundleIds.hammerspoon] {
			name = other
			XCTAssertFalse(peer.current(), other ?? "no name")
			XCTAssertNil(peer.acquireCLIImage(), other ?? "no name")
		}
		name = Identifiers.BundleIds.launcher
		XCTAssertTrue(peer.current())
		end(peer)
	}

	/// The numbers opened since `before`, folders or plain files.
	private func opened(since before: Set<Int32>, folders: Bool) -> [Int32] {
		openDescriptors().subtracting(before).sorted().filter { file in
			var value = stat()
			return fstat(file, &value) == 0 && (value.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR)) == folders
		}
	}

	/// The bundle moves in the middle of the first look made with the program in hand, a look that had already
	/// passed it: only one more look, once the folders are closed, can see it. Nothing is handed out.
	func testABundleLostOnceAProgramIsOpenGivesNoProgram() throws {
		let place = fixture.installation.surroundings.bundle, name = fixture.installation.surroundings.identifier
		var moved = false, before: Set<Int32>?
		fixture.installation.surroundings.bundle = { moved ? URL(fileURLWithPath: "/a/Launcher.app") : place() }
		fixture.installation.surroundings.identifier = { [unowned self] in
			if let held = before, !opened(since: held, folders: false).isEmpty { moved = true; before = nil }
			return name()
		}
		let peer = try XCTUnwrap(fixture.acquire()), files = openDescriptors()
		before = files
		XCTAssertNil(peer.acquireConsoleImage())
		XCTAssertTrue(moved)
		XCTAssertEqual(openDescriptors(), files, "every file it opened is closed again")
		moved = false
		let lease = try XCTUnwrap(peer.acquireConsoleImage(), "the bundle is back")
		lease.requestRetirement()
		end(peer)
	}

	/// A folder on the way to the program that cannot be closed is a debt: no program, and the runtime stays held.
	func testAFolderThatCannotBeClosedKeepsTheRuntime() throws {
		let outside = openDescriptors(), peer = try XCTUnwrap(fixture.acquire()), before = openDescriptors()
		// The first look comes before anything is opened, the second one with the program in hand.
		during { [unowned self] in
			during { XCTAssertEqual(Darwin.close(self.opened(since: before, folders: true).last ?? -1), 0) }
		}
		OwnedRuntimeInstallTrail.clearLastRefusal()
		XCTAssertNil(peer.acquireConsoleImage())
		XCTAssertEqual(OwnedRuntimeInstallTrail.lastRefusal(or: OwnedRuntimeInstallFailure.copy), "protection", "the close is the cause")
		XCTAssertEqual(openDescriptors(), before, "everything else was closed")
		XCTAssertFalse(peer.current())
		peer.requestRetirement()
		XCTAssertFalse(peer.retired())
		XCTAssertThrowsError(try OwnedRuntimeServiceLifecycleLock.fixtureAcquire(parent: fixture.locks, exclusive: true), "an installer still waits")
		for file in openDescriptors().subtracting(outside) { XCTAssertEqual(Darwin.close(file), 0, "only this test gives them back") }
	}

	func testAProgramThatCannotBeClosedKeepsTheRuntime() throws {
		let outside = openDescriptors(), peer = try XCTUnwrap(fixture.acquire()), before = openDescriptors()
		during { [unowned self] in
			during {
				self.during {
					XCTAssertEqual(Darwin.close(self.opened(since: before, folders: false).last ?? -1), 0)
					// The runtime changes at the same moment, so the program is not handed out.
					XCTAssertTrue(FileManager.default.createFile(atPath: self.fixture.runtime.path + "/extra", contents: nil))
				}
			}
		}
		XCTAssertNil(peer.acquireConsoleImage())
		try FileManager.default.removeItem(at: fixture.runtime.appendingPathComponent("extra"))
		peer.requestRetirement()
		XCTAssertFalse(peer.retired())
		for file in openDescriptors().subtracting(outside) { XCTAssertEqual(Darwin.close(file), 0, "only this test gives them back") }
	}

	/// Another file of the same size and rights under the lease's number is not the program that was leased.
	func testATwinUnderTheLeasesNumberIsNotTheProgram() throws {
		let peer = try XCTUnwrap(fixture.acquire()), before = openDescriptors()
		let lease = try XCTUnwrap(peer.acquireCLIImage())
		let number = try XCTUnwrap(opened(since: before, folders: false).first)
		let twin = fixture.launcher.parent.path + "/twin"
		XCTAssertTrue(FileManager.default.createFile(atPath: twin, contents: Data("program".utf8)))
		XCTAssertEqual(Darwin.chmod(twin, 0o755), 0)
		XCTAssertTrue(lease.current())
		let kept = Darwin.dup(number), other = Darwin.open(twin, O_RDONLY)
		XCTAssertEqual(Darwin.dup2(other, number), number)
		XCTAssertFalse(lease.current())
		XCTAssertEqual(Darwin.dup2(kept, number), number)
		XCTAssertTrue(lease.current())
		[kept, other].forEach { Darwin.close($0) }
		lease.requestRetirement()
		end(peer)
	}

	/// The number of a file names it on its own volume only.
	func testTheSameNumberOnAnotherVolumeIsNotTheProgram() throws {
		let peer = try XCTUnwrap(fixture.acquire()), before = openDescriptors()
		let lease = try XCTUnwrap(peer.acquireCLIImage())
		defer { lease.requestRetirement(); end(peer) }
		let number = try XCTUnwrap(opened(since: before, folders: false).first)
		let other = try OtherVolumeFile.sameNumber(as: lease.executablePath, contents: Data(contentsOf: URL(fileURLWithPath: lease.executablePath)))
		defer { Darwin.unlink(other) }
		let kept = Darwin.dup(number), file = Darwin.open(other, O_RDONLY)
		defer { [kept, file].forEach { Darwin.close($0) } }
		XCTAssertEqual(Darwin.dup2(file, number), number)
		XCTAssertFalse(lease.current())
		XCTAssertEqual(Darwin.dup2(kept, number), number)
		XCTAssertTrue(lease.current())
	}

	/// The same process is the same number, group and instant of birth, still alive, and nothing less.
	func testOneDifferenceIsAnotherProcess() {
		var original = ergopti_owned_program_observation()
		original.process_id = 42; original.process_group_id = 42; original.start_seconds = 7; original.start_microseconds = 8
		XCTAssertTrue(Peer.sameBirth(original, original))
		let changes: [(String, (inout ergopti_owned_program_observation) -> Void)] = [
			("an error", { $0.error_code = ESRCH }), ("ended", { $0.nonlive = true }), ("another number", { $0.process_id = 43 }),
			("another group", { $0.process_group_id = 43 }), ("another second", { $0.start_seconds = 6 }),
			("another instant", { $0.start_microseconds = 9 }),
		]
		for (name, change) in changes {
			var current = original
			change(&current)
			XCTAssertFalse(Peer.sameBirth(original, current), name)
		}
	}

	func testOnlyAChildOfThisProcessHasItAsParent() throws {
		let child = try OwnedRuntimeInstalledPeerFixture.child()
		defer { OwnedRuntimeInstalledPeerFixture.end(child) }
		XCTAssertTrue(Peer.fixtureCurrentNativeParent(child))
		for (name, other) in [("this process", getpid()), ("its parent", getppid()), ("no process", 0), ("a group", -child)] {
			XCTAssertFalse(Peer.fixtureCurrentNativeParent(other), name)
		}
	}
}
#endif
