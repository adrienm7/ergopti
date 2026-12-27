// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstalledPeerRefusalTests.swift

// ==============================================================================
// MODULE: Owned Runtime Installed Peer Refusal Tests
// DESCRIPTION:
// The launcher's hold on the installed runtime at its edges: one refused look at
// its signer, a launcher folder that moves, a lease whose file is no longer the
// one it opened, an owner nobody refers to, and locks that are given back.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstalledPeerRefusalTests: XCTestCase {
	private typealias Fixture = OwnedRuntimeInstalledPeerFixture
	private var fixture: Fixture!
	private var files: Set<Int32> = []
	private var questions = 0
	private let other = Data("another signer".utf8)

	override func setUpWithError() throws { fixture = try Fixture(); files = openDescriptors(); questions = 0 }
	override func tearDownWithError() throws {
		XCTAssertEqual(openDescriptors(), files, "every file is closed again")
		try fixture.remove()
	}

	/// Counts the questions about a signer, and answers another one for those `lies` picks.
	private func countSigner(_ lies: @escaping (Int) -> Bool = { _ in false }) {
		let first = fixture.installation.surroundings.system.certificate
		fixture.installation.surroundings.system.certificate = { [unowned self] fields in
			questions += 1
			return lies(questions) ? other : first(fields)
		}
	}
	/// How many questions the publisher identity asks to say it is still current.
	private func questionsOfOneIdentityLook() throws -> Int {
		let identity = try OwnedRuntimePublisherIdentity.acquireLauncher(in: fixture.installation.surroundings).get()
		defer { XCTAssertTrue(identity.retire()) }
		let before = questions
		XCTAssertTrue(identity.current())
		return questions - before
	}
	private func end(_ peer: Fixture.Peer) {
		peer.requestRetirement()
		XCTAssertTrue(peer.retired())
	}

	func testTheInstalledRuntimeIsTheSystemsProtectedOne() {
		let real = Fixture.Peer.Installation()
		XCTAssertEqual(real.runtime.path, "/Library/Application Support/\(kOwnedRuntimeSystemFolderName)/Runtime")
		XCTAssertTrue(real.runtime.hasDirectoryPath)
		XCTAssertTrue(real.protected)
		XCTAssertEqual(real.owner, 0, "its programs are root's")
		XCTAssertNotNil(real.guest(getpid()), "the running code of a process is asked for by its number")
	}

	func testAnyUserButRootMayRunTheLauncher() throws {
		fixture.installation.surroundings.users = { (1, 1) }
		end(try XCTUnwrap(fixture.acquire()))
	}

	func testARunningCodeSecurityDidNotVouchForIsRefused() {
		let first = fixture.installation.surroundings.principal
		var calls = 0
		fixture.installation.surroundings.principal = {
			calls += 1
			return calls == 1 ? first() : (errSecCSStaticCodeNotFound, first().1)
		}
		XCTAssertNil(fixture.acquire())
		XCTAssertEqual(fixture.asked, [])
	}

	/// Both times one look reads the certificate, another signer is shown: the launcher's own is compared before the products are read with it.
	func testAnotherSignerOnTheSecondLookChecksNoProduct() {
		let principal = fixture.installation.surroundings.principal, certificate = fixture.installation.surroundings.system.certificate
		var calls = 0, lies = 0
		fixture.installation.surroundings.principal = { calls += 1; if calls == 2 { lies = 2 }; return principal() }
		fixture.installation.surroundings.system.certificate = { [other] fields in
			if lies > 0 { lies -= 1; return other }
			return certificate(fields)
		}
		XCTAssertNil(fixture.acquire())
		XCTAssertEqual(fixture.asked, [])
	}

	func testEveryProofIsFollowedByOneMoreLookAtTheSigner() throws {
		countSigner()
		let one = try questionsOfOneIdentityLook()
		XCTAssertGreaterThan(one, 0)
		var checkedAt = 0
		fixture.installation.validate = { [unowned self] _, _ in checkedAt = questions }
		let peer = try XCTUnwrap(fixture.acquire())
		defer { end(peer) }
		XCTAssertEqual(questions - checkedAt, 2 * one, "once the products were read: the identity, then the running code itself")
		questions = 0
		XCTAssertTrue(peer.current())
		XCTAssertEqual(questions, 2 * one, "and again at every later look")
	}

	func testALauncherWithMoreThanItsFolderIsStillHeld() throws {
		let pipe = fixture.launcher.bundle.appendingPathComponent("pipe")
		XCTAssertEqual(mkfifo(pipe.path, 0o600), 0)
		end(try XCTUnwrap(fixture.acquire()))
	}

	/// Answers another folder, once, at the look that takes the launcher's folder.
	private func launcherFolder(_ folder: URL) {
		let bundle = fixture.installation.surroundings.bundle, lifecycle = fixture.installation.lifecycle
		var next = false
		fixture.installation.lifecycle = { next = true; return lifecycle() }
		fixture.installation.surroundings.bundle = { if next { next = false; return folder }; return bundle() }
	}

	func testTheLaunchersFolderMustStayWhereItWasTaken() throws {
		let folder = fixture.launcher.parent.appendingPathComponent("Taken.app")
		let moved = fixture.launcher.parent.appendingPathComponent("Moved.app")
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		launcherFolder(folder)
		let peer = try XCTUnwrap(fixture.acquire())
		XCTAssertTrue(peer.current())
		XCTAssertEqual(rename(folder.path, moved.path), 0)
		XCTAssertFalse(peer.current(), "moved while held")
		end(peer)
		XCTAssertEqual(rename(moved.path, folder.path), 0)
		fixture.answerWell()
		launcherFolder(folder)
		fixture.installation.validate = { _, _ in XCTAssertEqual(rename(folder.path, moved.path), 0) }
		XCTAssertNil(fixture.acquire(), "moved during the check")
	}

	private func number(_ lease: Fixture.Peer.ImageLease) throws -> Int32 {
		try XCTUnwrap(Mirror(reflecting: lease).superclassMirror?.children.first { $0.label == "descriptor" }?.value as? Int32)
	}

	func testALeaseHoldingAnotherFileIsNoLongerCurrent() throws {
		let peer = try XCTUnwrap(fixture.acquire())
		defer { end(peer) }
		let lease = try XCTUnwrap(peer.acquireCLIImage())
		defer { lease.requestRetirement() }
		XCTAssertTrue(lease.current())
		// The other program has the same size, mode and owner: only its identity tells them apart.
		let other = open(Fixture.Peer.Image.console.program(in: fixture.runtime).path, O_RDONLY)
		XCTAssertGreaterThanOrEqual(other, 0)
		XCTAssertEqual(dup2(other, try number(lease)), try number(lease))
		close(other)
		XCTAssertFalse(lease.current())
		XCTAssertTrue(peer.current())
	}

	func testAProgramWhoseFolderGetsNumberZeroIsStillLeased() throws {
		let peer = try XCTUnwrap(fixture.acquire())
		defer { end(peer) }
		let saved = dup(STDIN_FILENO)
		XCTAssertGreaterThan(saved, STDERR_FILENO)
		defer { dup2(saved, STDIN_FILENO); close(saved) }
		close(STDIN_FILENO)
		for lease in [peer.acquireConsoleImage() as Fixture.Peer.ImageLease?, peer.acquireCLIImage()] {
			XCTAssertNotNil(lease)
			lease?.requestRetirement()
		}
	}

	func testADroppedLeaseEndsItself() throws {
		let peer = try XCTUnwrap(fixture.acquire())
		let held = openFileCount()
		XCTAssertNotNil(peer.acquireCLIImage())
		XCTAssertEqual(openFileCount(), held)
		end(peer)
	}

	func testALeaseThatCouldNotCloseEndsTheProof() throws {
		let peer = try XCTUnwrap(fixture.acquire())
		let lease = try XCTUnwrap(peer.acquireCLIImage())
		XCTAssertEqual(close(try number(lease)), 0)
		lease.requestRetirement()
		XCTAssertFalse(peer.current())
		XCTAssertNil(peer.acquireConsoleImage())
		peer.requestRetirement()
		XCTAssertFalse(peer.retired())
		// The refused owner keeps its lock for good: the test alone gives back what it holds.
		for left in openDescriptors().subtracting(files) { XCTAssertEqual(close(left), 0) }
	}

	func testAnOwnerIsKeptExactlyWhileItHoldsSomething() throws {
		weak var released: Fixture.Peer?
		weak var refused: Fixture.Peer?
		do {
			let peer = try XCTUnwrap(fixture.acquire())
			released = peer
			end(peer)
		}
		XCTAssertNil(released)
		do {
			let peer = try XCTUnwrap(fixture.acquire())
			refused = peer
			let lease = try XCTUnwrap(peer.acquireCLIImage())
			XCTAssertEqual(close(try number(lease)), 0)
			lease.requestRetirement()
			peer.requestRetirement()
		}
		XCTAssertNotNil(refused)
		for left in openDescriptors().subtracting(files) { XCTAssertEqual(close(left), 0) }
	}

	/// Whether another thread gets an answer: it cannot while a lock was left taken.
	private func answersElsewhere(_ question: @escaping () -> Void) -> Bool {
		let answered = DispatchSemaphore(value: 0)
		Thread.detachNewThread { question(); answered.signal() }
		return answered.wait(timeout: .now() + 5) == .success
	}

	func testEveryCallLeavesTheOwnerFreeForOtherThreads() throws {
		let peer = try XCTUnwrap(fixture.acquire())
		let lease = try XCTUnwrap(peer.acquireCLIImage())
		var actions: posix_spawn_file_actions_t?
		XCTAssertEqual(posix_spawn_file_actions_init(&actions), 0)
		defer { posix_spawn_file_actions_destroy(&actions) }
		XCTAssertNoThrow(try lease.installLifecycleInheritance(actions: &actions))
		XCTAssertTrue(answersElsewhere { XCTAssertTrue(peer.current()) }, "after an inheritance")
		lease.requestRetirement()
		XCTAssertFalse(peer.retired())
		XCTAssertTrue(answersElsewhere { XCTAssertFalse(peer.retired()) }, "after a question")
		peer.requestRetirement()
		XCTAssertTrue(answersElsewhere { XCTAssertTrue(peer.retired()) }, "after a retirement")
	}

	func testOnlyARunningChildOfThisProcessIsItsChild() throws {
		let child = try Fixture.child()
		defer { Fixture.end(child) }
		XCTAssertTrue(Fixture.Peer.fixtureCurrentNativeParent(child))
		XCTAssertFalse(Fixture.Peer.fixtureCurrentNativeParent(getppid()), "its parent")
		XCTAssertFalse(Fixture.Peer.fixtureCurrentNativeParent(getpid()), "itself")
		XCTAssertFalse(Fixture.Peer.fixtureCurrentNativeParent(0))
		XCTAssertFalse(Fixture.Peer.fixtureCurrentNativeParent(Int32.max), "nothing has that number")
	}
}
#endif
