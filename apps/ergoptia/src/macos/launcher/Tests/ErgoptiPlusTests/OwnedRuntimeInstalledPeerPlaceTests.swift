// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstalledPeerPlaceTests.swift

// ==============================================================================
// MODULE: Owned Runtime Installed Peer Place Tests
// DESCRIPTION:
// The installed runtime when the disk or the system changes its mind between two
// looks: a folder above it that moved, another program at its old place, a user or
// a bundle that answers otherwise the next time, a number that is not free. Each
// check is reached with everything else in order, and the cause that is kept names it.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstalledPeerPlaceTests: XCTestCase {
	private typealias Peer = OwnedRuntimeInstalledPeerOwner
	private typealias Trail = OwnedRuntimeInstallTrail
	private struct Untraced: Error {}
	private var fixture: OwnedRuntimeInstalledPeerFixture!

	override func setUpWithError() throws { fixture = try OwnedRuntimeInstalledPeerFixture() }
	override func tearDownWithError() throws { fixture?.installation = .init(); try fixture?.remove(); fixture = nil }
	private func end(_ peer: Peer) { peer.requestRetirement(); XCTAssertTrue(peer.retired()) }
	/// The cause this thread keeps of what the work refused, or nil when it traced none.
	private func cause(_ work: () throws -> Void) rethrows -> String? {
		Trail.clearLastRefusal()
		try work()
		let kept = Trail.lastRefusal(or: Untraced())
		return kept.hasPrefix("untraced-") ? nil : kept
	}

	// ==============================
	// ==============================
	// ======= 1/ The Request =======
	// ==============================
	// ==============================

	/// Root is refused before anything else is asked: an ordinary user that it would become later changes nothing.
	func testTheUserIsAskedBeforeThePlace() throws {
		let good = fixture.installation.surroundings
		var placed = false
		fixture.installation.surroundings.users = { placed ? good.users() : (0, 0) }
		fixture.installation.surroundings.bundle = { placed = true; return good.bundle() }
		XCTAssertNil(fixture.acquire())
		XCTAssertFalse(placed)
		placed = true
		end(try XCTUnwrap(fixture.acquire()))
	}

	/// The launcher's place is asked once for the request and twice for its identity, before its folder is opened.
	func testAPlaceThatChangesWhileTheIdentityIsReadIsRefused() throws {
		let place = fixture.installation.surroundings.bundle
		let other = fixture.launcher.parent.appendingPathComponent("Other.app")
		try FileManager.default.createDirectory(at: other, withIntermediateDirectories: false)
		for wrong in 2...3 {
			var asked = 0
			fixture.installation.surroundings.bundle = { asked += 1; return asked == wrong ? other : place() }
			XCTAssertNil(fixture.acquire(), "answer \(wrong)")
			XCTAssertGreaterThanOrEqual(asked, wrong)
		}
	}

	/// The lock is looked at for itself, then for what an unfinished install would forbid.
	func testTheLockIsLookedAtTwice() throws {
		let launcher = try OwnedRuntimePublisherFixture()
		defer { XCTAssertNoThrow(try launcher.remove()) }
		var asked = 0, code: SecStaticCode?
		var site = OwnedRuntimeHelperSite(surroundings: launcher.surroundings())
		site.surroundings.system.certificate = { [leaf = launcher.leaf] _ in asked += 1; return leaf }
		site.publisher = { [here = site.surroundings] in try? OwnedRuntimePublisherIdentity.acquireLauncher(in: here).get() }
		site.support = fixture.locks; site.protected = false
		XCTAssertEqual(SecStaticCodeCreateWithPath(URL(fileURLWithPath: "/bin/sh") as CFURL, [], &code), errSecSuccess)
		var installed = OwnedRuntimeInstalledPublisher.Installation()
		installed.runtime = fixture.runtime; installed.protected = false
		installed.code = { [code] _ in code }
		installed.leaf = { [leaf = launcher.leaf] _ in leaf }
		installed.validate = { _, _ in }
		XCTAssertTrue(try OwnedRuntimeServiceLifecycleLock.fixtureAcquire(parent: fixture.locks, exclusive: true, create: true).retire())
		var look = 0
		fixture.installation.lifecycle = { [site] in
			let held = OwnedRuntimeServiceLifecycleLock.acquireShared(site, installed: { OwnedRuntimeInstalledPublisher.acquire(installed) })
			asked = 0
			XCTAssertEqual(held?.current(), true)
			look = asked; asked = 0
			return held
		}
		let peer = try XCTUnwrap(fixture.acquire())
		XCTAssertGreaterThan(look, 0)
		XCTAssertEqual(asked, 2 * look, "when the runtime is taken")
		asked = 0
		XCTAssertTrue(peer.current())
		XCTAssertEqual(asked, 2 * look, "at each look")
		end(peer)
	}

	// ===============================
	// ===============================
	// ======= 2/ The Programs =======
	// ===============================
	// ===============================

	/// With one more free number at a time, each folder in turn cannot be opened, then the program itself: the
	/// source is the cause each time, never what would have been read of it.
	func testAProgramThatCannotBeOpenedIsNamedAsTheSource() throws {
		let peer = try XCTUnwrap(fixture.acquire())
		defer { end(peer) }
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
		var causes: [String?] = [], lease: Peer.ConsoleImageLease?
		for limit in 4..<former.rlim_cur where lease == nil {
			var tight = former
			tight.rlim_cur = limit
			causes.append(cause {
				let set = setrlimit(RLIMIT_NOFILE, &tight)
				lease = peer.acquireConsoleImage()
				let restored = setrlimit(RLIMIT_NOFILE, &former)
				XCTAssertEqual([set, restored], [0, 0])
			})
		}
		try XCTUnwrap(lease).requestRetirement()
		XCTAssertEqual(causes.last, .some(nil), "with numbers enough, nothing is refused")
		let named = causes.dropLast().compactMap { $0 }.filter { !$0.hasPrefix("source-duplicate-") }
		XCTAssertGreaterThanOrEqual(named.count, Peer.Image.console.folders.count + 1)
		XCTAssertEqual(Set(named), ["source"])
	}

	/// A folder under the program's name is refused for what it is, without looking at the runtime again.
	func testAFolderUnderTheProgramsNameIsRefusedAtOnce() throws {
		let program = Peer.Image.console.program(in: fixture.runtime)
		try FileManager.default.removeItem(at: program)
		try FileManager.default.createDirectory(at: program, withIntermediateDirectories: false)
		let users = fixture.installation.surroundings.users
		var asked = 0
		fixture.installation.surroundings.users = { asked += 1; return users() }
		let peer = try XCTUnwrap(fixture.acquire())
		asked = 0
		XCTAssertTrue(peer.current())
		let look = asked
		asked = 0
		XCTAssertNil(peer.acquireConsoleImage())
		XCTAssertEqual(asked, look)
		end(peer)
	}

	/// Process 1 starts every other one: a program of this runtime is like any other, whatever its number.
	func testTheFirstProcessIsJudgedLikeAnyOther() throws {
		try AdministratorRoom.run { room in
			let fixture = try OwnedRuntimeInstalledPeerFixture()
			try fixture.recognize(.console)
			room.asFirstProcess {
				let first = ergopti_owned_program_observe(1)
				room.equal(first.error_code, 0, "observed")
				room.equal(first.process_group_id, 1, "leads its group")
				room.equal(Peer.guestLeaf(first, .console, in: fixture.installation), fixture.guestLeaf, "its signer")
			}
		}
	}

	// ==============================
	// ==============================
	// ======= 3/ The Folders =======
	// ==============================
	// ==============================

	/// The runtime in a folder of its own that has moved. The tree, held by its numbers, follows it; the old
	/// path leads to another program, which also stands under the lease's number.
	/// - Parameter other: Makes that program under the old path, given the program that was leased.
	private func leaseAfterTheMove(_ other: (_ old: URL, _ leased: String) throws -> Void) throws {
		let place = fixture.launcher.parent.appendingPathComponent("Place"), files = FileManager.default
		try files.createDirectory(at: place, withIntermediateDirectories: false)
		let runtime = place.appendingPathComponent("Runtime"), former = fixture.runtime
		try files.moveItem(at: former, to: runtime)
		fixture.installation.runtime = runtime
		let peer = try XCTUnwrap(fixture.acquire()), before = openDescriptors()
		let lease = try XCTUnwrap(peer.acquireCLIImage())
		defer { lease.requestRetirement(); end(peer) }
		let number = try XCTUnwrap(openDescriptors().subtracting(before).first)
		let tree = try XCTUnwrap(Mirror(reflecting: peer).children.first { $0.label == "runtimeTree" }?.value)
		let ancestors = try XCTUnwrap(Mirror(reflecting: tree).children.first { $0.label == "ancestors" }?.value as? [Int32])
		// The last three are the folder above the place, the place, and the runtime.
		let above = ancestors[ancestors.count - 3]
		XCTAssertTrue(lease.current())

		let elsewhere = fixture.launcher.parent.appendingPathComponent("Elsewhere")
		try files.createDirectory(at: elsewhere, withIntermediateDirectories: false)
		let moved = elsewhere.appendingPathComponent("Place")
		XCTAssertEqual(Darwin.rename(place.path, moved.path), 0)
		try other(place, Peer.Image.cli.program(in: moved.appendingPathComponent("Runtime")).path)
		let program = Peer.Image.cli.program(in: runtime).path
		let opened = Darwin.open(elsewhere.path, O_RDONLY | O_DIRECTORY), file = Darwin.open(program, O_RDONLY)
		let aboveKept = Darwin.dup(above), fileKept = Darwin.dup(number)
		defer { [opened, file, aboveKept, fileKept].forEach { Darwin.close($0) } }
		XCTAssertEqual(Darwin.dup2(opened, above), above)
		XCTAssertTrue(peer.current(), "the tree finds everything where it now is")
		XCTAssertEqual(Darwin.dup2(file, number), number)
		XCTAssertFalse(lease.current(), "another program at the old path and under the number")
		XCTAssertEqual(Darwin.dup2(aboveKept, above), above)
		XCTAssertEqual(Darwin.dup2(fileKept, number), number)
		try files.removeItem(at: place)
		XCTAssertEqual(Darwin.rename(moved.path, place.path), 0)
		XCTAssertTrue(lease.current(), "all is back")
	}

	func testAnotherProgramAtTheOldPathIsNotTheLeasedOne() throws {
		try leaseAfterTheMove { old, _ in
			let program = Peer.Image.cli.program(in: old.appendingPathComponent("Runtime"))
			try FileManager.default.createDirectory(at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
			try Data("program".utf8).write(to: program)
			XCTAssertEqual(Darwin.chmod(program.path, 0o755), 0)
		}
	}

	func testTheSameNumberOnAnotherVolumeAtTheOldPathIsNotTheLeasedOne() throws {
		var there: URL?
		defer { if let there { XCTAssertNoThrow(try FileManager.default.removeItem(at: there)) } }
		try leaseAfterTheMove { old, leased in
			let made = try OtherVolumeFile.sameNumber(as: leased, contents: Data("program".utf8))
			let folder = URL(fileURLWithPath: made + "-place")
			there = folder
			let program = Peer.Image.cli.program(in: folder.appendingPathComponent("Runtime"))
			try FileManager.default.createDirectory(at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
			XCTAssertEqual(Darwin.rename(made, program.path), 0)
			XCTAssertEqual(Darwin.symlink(folder.path, old.path), 0)
		}
	}
}
#endif
