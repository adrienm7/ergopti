// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstalledPeerCustodyTests.swift

// ==============================================================================
// MODULE: Owned Runtime Installed Peer Custody Tests
// DESCRIPTION:
// The launcher starts an installed program only while it still holds the very
// runtime it checked: same launcher, same signer, same files, no unfinished
// install. Each of those is broken alone, and everything opened is closed.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstalledPeerCustodyTests: XCTestCase {
	typealias Fixture = OwnedRuntimeInstalledPeerFixture
	private var fixture: Fixture!
	private var filesBefore = 0
	private let other = Data("another signer".utf8)

	override func setUpWithError() throws {
		fixture = try Fixture()
		filesBefore = openFileCount()
	}
	override func tearDownWithError() throws {
		XCTAssertEqual(openFileCount(), filesBefore, "every file is closed again")
		try fixture.remove()
	}

	/// Both kinds of lease behind one name.
	private func pin(_ image: Fixture.Peer.Image, _ peer: Fixture.Peer) -> Fixture.Peer.ImageLease? {
		image == .cli ? peer.acquireCLIImage() : peer.acquireConsoleImage()
	}
	private func end(_ peer: Fixture.Peer, line: UInt = #line) {
		peer.requestRetirement()
		XCTAssertTrue(peer.retired(), line: line)
	}

	func testTheInstalledRuntimeIsHeldUntilItIsGivenBack() throws {
		let peer = try XCTUnwrap(fixture.acquire())
		XCTAssertEqual(fixture.asked, [fixture.runtime.path + " one signer"])
		XCTAssertTrue(peer.current())
		XCTAssertFalse(peer.retired())
		XCTAssertThrowsError(try OwnedRuntimeServiceLifecycleLock.fixtureAcquire(parent: fixture.locks, exclusive: true),
			"no installer replaces the runtime meanwhile")
		end(peer)
		XCTAssertFalse(peer.current())
		XCTAssertNil(peer.acquireCLIImage())
		end(peer)
		XCTAssertTrue(try OwnedRuntimeServiceLifecycleLock.fixtureAcquire(parent: fixture.locks, exclusive: true).retire())
	}

	/// What could not be closed may still be in use: the lock is kept, and no installer replaces the runtime.
	func testARuntimeThatCouldNotBeGivenBackStaysHeld() throws {
		func opened(_ lease: Bool) throws -> (Fixture.Peer, Fixture.Peer.ImageLease?, [Int32]) {
			let before = openDescriptors()
			let peer = try XCTUnwrap(fixture.acquire())
			let image = lease ? peer.acquireCLIImage() : nil
			return (peer, image, openDescriptors().subtracting(before).sorted())
		}
		let files = openDescriptors()
		var lockFile = stat()
		let (first, _, all) = try opened(false)
		XCTAssertEqual(lstat(fixture.locks.path + "/.runtime-service-lifecycle-lock", &lockFile), 0)
		end(first)
		for (index, lease) in all.indices.map({ ($0, false) }) + [(all.count, true)] {
			let (peer, image, descriptors) = try opened(lease)
			var value = stat()
			XCTAssertEqual(fstat(descriptors[index], &value), 0)
			XCTAssertEqual(Darwin.close(descriptors[index]), 0)
			image?.requestRetirement()
			XCTAssertNotEqual(image?.retired(), true)
			peer.requestRetirement()
			XCTAssertFalse(peer.retired(), "\(index)")
			let installer = try? OwnedRuntimeServiceLifecycleLock.fixtureAcquire(parent: fixture.locks, exclusive: true)
			XCTAssertEqual(installer != nil, value.st_ino == lockFile.st_ino, "\(index)")
			XCTAssertNotEqual(installer?.retire(), false)
			for left in openDescriptors().subtracting(files) { XCTAssertEqual(Darwin.close(left), 0) }
		}
	}

	func testEachThingThatMustHoldAtTheStartIsChecked() {
		let guards: [(String, () -> Void)] = [
			("root", { self.fixture.installation.surroundings.users = { (0, 0) } }),
			("another effective user", { self.fixture.installation.surroundings.users = { (501, 0) } }),
			("another application", { self.fixture.installation.surroundings.identifier = { Identifiers.BundleIds.hammerspoon } }),
			("no bundle", { self.fixture.installation.surroundings.bundle = { [parent = self.fixture.launcher.parent] in parent } }),
			("no running code", { self.after(1) { (errSecCSStaticCodeNotFound, nil) } }),
			("running code without its value", { self.after(1) { (errSecSuccess, nil) } }),
			("another signer than the launcher's", anotherSignerAfterThePublisher),
			("no lock", { self.fixture.installation.lifecycle = { nil } }),
			("no runtime", { self.fixture.installation.runtime = self.fixture.locks.appendingPathComponent("absent") }),
			("no launcher folder", {
				var calls = 0
				let bundle = self.fixture.launcher.bundle, absent = self.fixture.locks.appendingPathComponent("absent.app")
				self.fixture.installation.lifecycle = { [first = self.fixture.installation.lifecycle] in calls = 1; return first() }
				self.fixture.installation.surroundings.bundle = { calls == 0 ? bundle : absent }
			}),
			("a product by another signer", { self.fixture.installation.validate = { _, _ in throw OwnedRuntimeInstallFailure.signature } }),
			("a file added during the check", {
				self.fixture.installation.validate = { runtime, _ in try Data().write(to: runtime.appendingPathComponent("extra")) }
			}),
			("the launcher changed during the check", {
				self.fixture.installation.validate = { _, _ in try self.fixture.launcher.writeProgram() }
			}),
			("the lock lost during the check", {
				self.fixture.installation.validate = { _, _ in
					try FileManager.default.removeItem(at: self.fixture.locks.appendingPathComponent(".runtime-service-lifecycle-lock"))
				}
			}),
			("an unfinished install", {
				self.fixture.installation.validate = { _, _ in
					try Data().write(to: self.fixture.locks.appendingPathComponent(".runtime-install-journal"))
				}
			}),
		]
		for (name, breaking) in guards {
			fixture.answerWell()
			breaking()
			XCTAssertNil(fixture.acquire(), name)
			XCTAssertEqual(openFileCount(), filesBefore, name)
			XCTAssertNoThrow(try repair(), name)
		}
		fixture.answerWell()
		XCTAssertNoThrow(end(try XCTUnwrap(fixture.acquire())))
	}
	private func repair() throws {
		for left in [fixture.runtime.appendingPathComponent("extra"), fixture.locks.appendingPathComponent(".runtime-install-journal")]
		where FileManager.default.fileExists(atPath: left.path) { try FileManager.default.removeItem(at: left) }
	}
	/// The running code answers well this many times, then like that.
	private func after(_ good: Int, _ then: @escaping () -> (OSStatus, SecCode?)) {
		let first = fixture.installation.surroundings.principal
		var calls = 0
		fixture.installation.surroundings.principal = { calls += 1; return calls <= good ? first() : then() }
	}
	/// Once the publisher is proven, the running code shows another certificate.
	private func anotherSignerAfterThePublisher() {
		let first = fixture.installation.surroundings.system.certificate, principal = fixture.installation.surroundings.principal
		var asked = 0
		fixture.installation.surroundings.principal = { asked += 1; return principal() }
		fixture.installation.surroundings.system.certificate = { [other] in asked > 1 ? other : first($0) }
	}

	func testAnythingThatChangesLaterEndsTheProof() throws {
		var users: (real: uid_t, effective: uid_t) = (501, 501), identifier = Identifiers.BundleIds.launcher, leaf = fixture.launcher.leaf
		fixture.installation.surroundings.users = { users }
		fixture.installation.surroundings.identifier = { identifier }
		fixture.installation.surroundings.system.certificate = { _ in leaf }
		let peer = try XCTUnwrap(fixture.acquire())
		let journal = fixture.locks.appendingPathComponent(".runtime-install-journal")
		let changes: [(String, () throws -> Void, () throws -> Void)] = [
			("the user", { users = (502, 502) }, { users = (501, 501) }),
			("the application", { identifier = Identifiers.BundleIds.hammerspoon }, { identifier = Identifiers.BundleIds.launcher }),
			("the signer", { leaf = self.other }, { leaf = self.fixture.launcher.leaf }),
			("an unfinished install", { try Data().write(to: journal) }, { try FileManager.default.removeItem(at: journal) }),
		]
		for (name, change, back) in changes {
			try change()
			XCTAssertFalse(peer.current(), name)
			XCTAssertNil(peer.acquireCLIImage(), name)
			XCTAssertNil(peer.acquireConsoleImage(), name)
			try back()
			XCTAssertTrue(peer.current(), name)
		}
		try fixture.write(.console, "another program")
		XCTAssertFalse(peer.current(), "an installed file")
		end(peer)
	}

	func testAProgramIsHeldOpenUntilItsLeaseEnds() throws {
		for image in [Fixture.Peer.Image.console, .cli] {
			let peer = try XCTUnwrap(fixture.acquire())
			let held = openFileCount()
			let lease = try XCTUnwrap(pin(image, peer)), second = try XCTUnwrap(pin(image, peer))
			XCTAssertEqual(openFileCount(), held + 2, "one file for each lease, no folder")
			XCTAssertEqual(lease.executablePath, image.program(in: fixture.runtime).path)
			XCTAssertTrue(lease.current())
			XCTAssertFalse(lease.retired())
			lease.requestRetirement()
			lease.requestRetirement()
			XCTAssertTrue(lease.retired())
			XCTAssertFalse(lease.current())
			XCTAssertEqual(openFileCount(), held + 1)
			XCTAssertTrue(second.current(), "each lease ends alone")

			peer.requestRetirement()
			XCTAssertFalse(peer.retired(), "a program is still held")
			XCTAssertFalse(second.current())
			XCTAssertEqual(openFileCount(), held + 1, "the runtime stays held with it")
			second.requestRetirement()
			XCTAssertTrue(peer.retired())
			XCTAssertEqual(openFileCount(), filesBefore)
		}
	}

	func testTheTwoProgramsHaveTheirOwnPlacesAndRoles() {
		let root = URL(fileURLWithPath: "/runtime"), name = Identifiers.App.name
		let console = "/runtime/\(name)-Remap-Console.app"
		XCTAssertEqual(Fixture.Peer.Image.console.places(in: root).map(\.path), [console + "/Contents/MacOS/\(name)-Remap-Console", console])
		XCTAssertEqual(Fixture.Peer.Image.cli.places(in: root).map(\.path), ["/runtime/bin/\(name.lowercased())_remap_cli"])
		XCTAssertEqual(Fixture.Peer.Image.console.role, .console)
		XCTAssertEqual(Fixture.Peer.Image.cli.role, .cli)
	}

	func testAProgramOfAnotherOwnerIsNotLeased() throws {
		fixture.installation.owner = getuid() + 1
		let peer = try XCTUnwrap(fixture.acquire())
		let held = openFileCount()
		XCTAssertNil(peer.acquireConsoleImage())
		XCTAssertNil(peer.acquireCLIImage())
		XCTAssertEqual(openFileCount(), held)
		XCTAssertTrue(peer.current())
		end(peer)
	}

	func testAMissingProgramIsNotLeased() throws {
		for image in [Fixture.Peer.Image.console, .cli] {
			let program = image.program(in: fixture.runtime)
			try FileManager.default.removeItem(at: program)
			let peer = try XCTUnwrap(fixture.acquire())
			XCTAssertNil(pin(image, peer), "no program")
			end(peer)
			try FileManager.default.removeItem(at: program.deletingLastPathComponent())
			let second = try XCTUnwrap(fixture.acquire())
			XCTAssertNil(pin(image, second), "no folder")
			end(second)
			try fixture.write(image)
			try FileManager.default.removeItem(at: program)
			try FileManager.default.createDirectory(at: program, withIntermediateDirectories: false)
			let third = try XCTUnwrap(fixture.acquire())
			XCTAssertNil(pin(image, third), "a folder in its place")
			end(third)
			try FileManager.default.removeItem(at: program)
			try fixture.write(image)
		}
	}

	func testAStartedProgramKeepsTheInstallerOut() throws {
		let peer = try XCTUnwrap(fixture.acquire())
		let lease = try XCTUnwrap(peer.acquireCLIImage())
		var actions: posix_spawn_file_actions_t?
		XCTAssertEqual(posix_spawn_file_actions_init(&actions), 0)
		defer { posix_spawn_file_actions_destroy(&actions) }
		XCTAssertNoThrow(try lease.installLifecycleInheritance(actions: &actions))
		var arguments: [UnsafeMutablePointer<CChar>?] = [strdup("/bin/sleep"), strdup("60"), nil], environment: [UnsafeMutablePointer<CChar>?] = [nil]
		defer { arguments.forEach { free($0) } }
		var child: pid_t = 0
		XCTAssertEqual(posix_spawn(&child, "/bin/sleep", &actions, nil, &arguments, &environment), 0)
		lease.requestRetirement()
		end(peer)
		XCTAssertThrowsError(try OwnedRuntimeServiceLifecycleLock.fixtureAcquire(parent: fixture.locks, exclusive: true))
		Fixture.end(child)
		XCTAssertTrue(try OwnedRuntimeServiceLifecycleLock.fixtureAcquire(parent: fixture.locks, exclusive: true).retire())
	}

	func testAnEndedLeaseOrAChangedProgramIsNotInherited() throws {
		var actions: posix_spawn_file_actions_t?
		XCTAssertEqual(posix_spawn_file_actions_init(&actions), 0)
		defer { posix_spawn_file_actions_destroy(&actions) }
		func cause(_ lease: Fixture.Peer.ImageLease) -> OwnedRuntimeInstallFailure? {
			do { try lease.installLifecycleInheritance(actions: &actions); return nil } catch { return error as? OwnedRuntimeInstallFailure }
		}
		let peer = try XCTUnwrap(fixture.acquire())
		let lease = try XCTUnwrap(peer.acquireConsoleImage()), ended = try XCTUnwrap(peer.acquireConsoleImage())
		ended.requestRetirement()
		XCTAssertEqual(cause(ended), .cleanupPending)
		try fixture.write(.console, "another program")
		XCTAssertEqual(cause(lease), .mutated)
		lease.requestRetirement()
		end(peer)
	}
}
#endif
