// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeLifecycleLockCustodyTests.swift

// ==============================================================================
// MODULE: Owned Runtime Lifecycle Lock Custody Tests
// DESCRIPTION:
// What the lock between the services and an installer holds on to: the places of
// the administrator's helper, the image it runs from, the looks at its signer,
// the very file it took, and itself until everything was given back.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

/// The number the shared native header gives a child for the lock.
@_silgen_name("ergopti_owned_runtime_lifecycle_child_descriptor")
private func childLockDescriptor() -> Int32

final class OwnedRuntimeLifecycleLockCustodyTests: XCTestCase {
	private typealias Lock = OwnedRuntimeServiceLifecycleLock
	private var launcher: OwnedRuntimePublisherFixture!
	private var site = OwnedRuntimeHelperSite(), installation = OwnedRuntimeInstalledPublisher.Installation()
	private var signerQuestions = 0, installedQuestions = 0
	private var parent: URL { launcher.parent }
	private var locks: URL { parent.appendingPathComponent("Locks") }
	private var image: URL { parent.appendingPathComponent("Image.app") }
	private var runtime: URL { parent.appendingPathComponent("Runtime") }
	private var path: String { locks.path + "/.runtime-service-lifecycle-lock" }

	override func setUpWithError() throws {
		launcher = try OwnedRuntimePublisherFixture()
		for folder in [locks, image, runtime] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false) }
		try Data("core".utf8).write(to: runtime.appendingPathComponent("core"))
		var here = launcher.surroundings(), code: SecStaticCode?
		let signer = launcher.leaf
		here.system.certificate = { [unowned self] _ in signerQuestions += 1; return signer }
		site = OwnedRuntimeHelperSite(surroundings: here)
		site.publisher = { try? OwnedRuntimePublisherIdentity.acquireLauncher(in: here).get() }
		// The image that is leased is the running bundle, told apart here from the one the identity reads.
		site.surroundings.bundle = { [image] in image }
		site.support = locks; site.protected = false
		XCTAssertEqual(SecStaticCodeCreateWithPath(URL(fileURLWithPath: "/bin/sh") as CFURL, [], &code), errSecSuccess)
		installation.runtime = runtime; installation.protected = false
		installation.code = { [code] _ in code }
		installation.leaf = { [unowned self] _ in installedQuestions += 1; return signer }
		installation.validate = { _, _ in }
	}
	override func tearDownWithError() throws {
		site = .init(); installation = .init()
		try launcher.remove(); launcher = nil
	}
	private func shared() -> Lock? { Lock.acquireShared(site, installed: { OwnedRuntimeInstalledPublisher.acquire(self.installation) }) }
	private func makeFile() throws {
		XCTAssertTrue(try Lock.fixtureAcquire(parent: locks, exclusive: true, create: true).retire())
	}

	func testTheAdministratorsHelperWorksOnTheSystemsOwnFolders() {
		let real = OwnedRuntimeHelperSite()
		XCTAssertEqual(real.support.path, "/Library/Application Support/" + kOwnedRuntimeSystemFolderName)
		XCTAssertEqual(real.services.path, "/Library/LaunchDaemons")
		XCTAssertEqual(real.runtime.path, real.support.path + "/Runtime")
		XCTAssertTrue(real.support.hasDirectoryPath && real.services.hasDirectoryPath && real.runtime.hasDirectoryPath)
		XCTAssertTrue(real.protected, "both must belong to root")
	}

	func testOnlyTheRunningCodeOfThatSignerIsItsPrincipal() throws {
		let fixture = try OwnedRuntimeHelperFixture()
		defer { XCTAssertNoThrow(try fixture.remove()) }
		let helper = fixture.site.helper
		let publisher = try XCTUnwrap(helper.publisher())
		defer { XCTAssertTrue(publisher.retire()) }
		XCTAssertNotNil(helper.principal(signedBy: publisher))
		var other = helper
		other.surroundings.system.certificate = { _ in Data("another".utf8) }
		XCTAssertNil(other.principal(signedBy: publisher), "another signer")
		var refused = helper
		let answered = helper.surroundings.principal
		refused.surroundings.principal = { (errSecCSUnsigned, answered().1) }
		XCTAssertNil(refused.principal(signedBy: publisher), "a code Security did not vouch for")
	}

	/// The signer is looked at before the image and again after it, and so is the installed runtime's.
	func testEveryAdmissionLooksAtBothSignersTwice() throws {
		try makeFile()
		let publisher = try XCTUnwrap(site.publisher())
		defer { XCTAssertTrue(publisher.retire()) }
		let installed = try XCTUnwrap(OwnedRuntimeInstalledPublisher.acquire(installation))
		defer { XCTAssertTrue(installed.retire()) }
		signerQuestions = 0; installedQuestions = 0
		XCTAssertTrue(publisher.current() && installed.current())
		let one = (signerQuestions, installedQuestions)
		XCTAssertGreaterThan(min(one.0, one.1), 0)
		let held = try XCTUnwrap(shared())
		defer { XCTAssertTrue(held.retire()) }
		signerQuestions = 0; installedQuestions = 0
		XCTAssertTrue(held.current())
		XCTAssertEqual(signerQuestions, 2 * one.0)
		XCTAssertEqual(installedQuestions, 2 * one.1)
	}

	func testTheLeasedImageMustStayWhereItRuns() throws {
		try makeFile()
		let held = try XCTUnwrap(shared())
		defer { XCTAssertTrue(held.retire()) }
		try Data().write(to: image.appendingPathComponent("beside"))
		XCTAssertTrue(held.current(), "a launcher leases its bundle's place, not what an update puts in it")
		XCTAssertEqual(rename(image.path, parent.path + "/Moved.app"), 0)
		XCTAssertFalse(held.current())
	}

	func testTheInstallerLeasesItsWholeImage() throws {
		let held = try XCTUnwrap(Lock.acquireExclusive(site))
		defer { XCTAssertTrue(held.retire()) }
		XCTAssertTrue(held.current())
		try Data().write(to: image.appendingPathComponent("added"))
		XCTAssertFalse(held.current())
	}

	func testTheFileTakenIsTheOneThatIsHeld() throws {
		let held = try Lock.fixtureAcquire(parent: locks, exclusive: true, create: true)
		defer { XCTAssertTrue(held.retire()) }
		let taken = try XCTUnwrap(number(held))
		XCTAssertEqual(rename(path, path + "-former"), 0)
		XCTAssertTrue(FileManager.default.createFile(atPath: path, contents: nil, attributes: [.posixPermissions: 0o644]))
		XCTAssertEqual(chmod(path, 0o644), 0)
		let other = open(path, O_RDWR)
		XCTAssertGreaterThanOrEqual(other, 0)
		XCTAssertEqual(dup2(other, taken), taken)
		close(other)
		XCTAssertFalse(held.current(), "name and descriptor agree on a file that was never locked")
	}

	/// An owner nobody refers to any more is kept while it still holds something, and only then.
	func testAnOwnerIsKeptExactlyWhileItCouldNotGiveEverythingBack() throws {
		weak var released: Lock?
		weak var kept: Lock?
		do {
			let held = try Lock.fixtureAcquire(parent: locks, exclusive: true, create: true)
			released = held
			XCTAssertTrue(held.retire())
		}
		XCTAssertNil(released)
		var descriptor: Int32 = -1
		do {
			let held = try Lock.fixtureAcquire(parent: locks, exclusive: true)
			kept = held
			descriptor = try XCTUnwrap(number(held))
			XCTAssertTrue(held.fixtureObserveEarlierNativeCloseRefusal())
			XCTAssertFalse(held.retire())
		}
		XCTAssertNotNil(kept)
		// Only this test may give back what the refused owner still holds.
		XCTAssertEqual(close(descriptor), 0)
	}

	// ===============================
	// ===== 1.1) Descriptor 0 =====
	// ===============================

	/// Acquires with standard input closed at the last look before the file is opened, so the file gets number 0.
	private func withInputFree(_ body: () throws -> Void) rethrows {
		openSystemQueues()
		let saved = dup(STDIN_FILENO)
		XCTAssertGreaterThan(saved, STDERR_FILENO)
		defer { dup2(saved, STDIN_FILENO); close(saved) }
		try body()
	}
	/// The helper's site, running `once` at the first question about its signer after its identity is taken:
	/// that question comes just before the lock's file is opened.
	private func site(before once: @escaping () -> Void) -> OwnedRuntimeHelperSite {
		var armed = false
		var inside = site.surroundings
		inside.bundle = { [bundle = launcher.bundle] in bundle }
		let certificate = inside.system.certificate
		inside.system.certificate = { fields in
			if armed { armed = false; once() }
			return certificate(fields)
		}
		var here = site
		here.publisher = {
			let identity = try? OwnedRuntimePublisherIdentity.acquireLauncher(in: inside).get()
			armed = identity != nil
			return identity
		}
		return here
	}
	private func closingInput() -> OwnedRuntimeHelperSite { site(before: { close(STDIN_FILENO) }) }
	private func number(_ held: Lock) -> Int32? { Mirror(reflecting: held).children.first { $0.label == "descriptor" }?.value as? Int32 }

	func testAFileNumberedZeroIsTakenAndGivenBack() throws {
		for made in [false, true] {
			try withInputFree {
				let held = try XCTUnwrap(Lock.acquireExclusive(closingInput()), "made before: \(made)")
				XCTAssertEqual(number(held), STDIN_FILENO)
				XCTAssertTrue(held.current())
				XCTAssertTrue(held.retire())
				XCTAssertEqual(fcntl(STDIN_FILENO, F_GETFD), -1, "nothing else was left open under that number")
			}
		}
	}

	func testARefusedFileNumberedZeroIsClosed() throws {
		let first = try Lock.fixtureAcquire(parent: locks, exclusive: true, create: true)
		defer { XCTAssertTrue(first.retire()) }
		withInputFree {
			XCTAssertNil(Lock.acquireExclusive(closingInput()), "another installer holds it")
			XCTAssertEqual(fcntl(STDIN_FILENO, F_GETFD), -1)
		}
	}

	func testTheChildsNumberIsNeverTheLocksOwn() throws {
		let destination = childLockDescriptor()
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
		XCTAssertGreaterThan(former.rlim_cur, rlim_t(destination) + 16)
		// A long run may have given that number away: its file waits elsewhere meanwhile.
		let flags = fcntl(destination, F_GETFD), moved = fcntl(destination, F_DUPFD_CLOEXEC, destination + 1)
		if moved >= 0 { close(destination) }
		defer {
			if moved >= 0 {
				XCTAssertEqual(dup2(moved, destination), destination)
				_ = fcntl(destination, F_SETFD, flags)
				close(moved)
			}
		}
		var fillers: [Int32] = []
		defer { fillers.forEach { _ = close($0) } }
		// Every free number below the child's is taken, so the file gets exactly that one.
		let here = site(before: {
			while true {
				let next = open("/dev/null", O_RDONLY)
				if next < 0 || next >= destination { close(next); break }
				fillers.append(next)
			}
		})
		let held = try XCTUnwrap(Lock.acquireExclusive(here))
		defer { XCTAssertTrue(held.retire()) }
		XCTAssertEqual(number(held), destination)
		var actions: posix_spawn_file_actions_t?
		XCTAssertEqual(posix_spawn_file_actions_init(&actions), 0)
		defer { posix_spawn_file_actions_destroy(&actions) }
		XCTAssertThrowsError(try held.installInheritance(actions: &actions)) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .source)
		}
	}
}
#endif
