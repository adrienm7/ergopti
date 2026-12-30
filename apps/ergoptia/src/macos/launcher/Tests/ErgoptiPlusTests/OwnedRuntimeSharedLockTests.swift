// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeSharedLockTests.swift

// ==============================================================================
// MODULE: Owned Runtime Shared Lock Tests
// DESCRIPTION:
// The launcher holds the installed runtime with the others that use it, only
// while it and that runtime have one signer, and an installer waits for all of
// them. A lock that could not give everything back stays held.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

/// The descriptors open now.
func openDescriptors() -> Set<Int32> {
	Set((0..<min(getdtablesize(), 4096)).filter { descriptor in
		var value = stat()
		return fstat(descriptor, &value) == 0 && value.st_mode & mode_t(S_IFMT) != 0
	})
}
/// Closes the files a test left open on purpose since `before`: an owner that was refused its end keeps them for
/// good, and all the tests of a Mac share one process and its limit of open files.
func closeFilesLeft(since before: Set<Int32>) {
	for descriptor in openDescriptors().subtracting(before) { close(descriptor) }
}

final class OwnedRuntimeSharedLockTests: XCTestCase {
	private typealias Lock = OwnedRuntimeServiceLifecycleLock
	private var launcher: OwnedRuntimePublisherFixture!
	private var site = OwnedRuntimeHelperSite(), installation = OwnedRuntimeInstalledPublisher.Installation()
	private var signer = Data(), installedSigner: Data?
	private var locks: URL { launcher.parent.appendingPathComponent("Locks") }
	private var runtime: URL { launcher.parent.appendingPathComponent("Runtime") }
	private var files: Set<Int32> = []

	override func setUpWithError() throws { files = openDescriptors(); try begin() }
	override func tearDownWithError() throws {
		site = .init(); installation = .init()
		XCTAssertEqual(openDescriptors(), files, "every file is closed again")
		try launcher.remove(); launcher = nil
	}
	private func begin() throws {
		launcher = try OwnedRuntimePublisherFixture()
		for folder in [locks, runtime] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false) }
		try Data("core".utf8).write(to: runtime.appendingPathComponent("core"))
		XCTAssertTrue(try Lock.fixtureAcquire(parent: locks, exclusive: true, create: true).retire(), "an install made the file")
		signer = launcher.leaf; installedSigner = launcher.leaf
		var here = launcher.surroundings(), code: SecStaticCode?
		here.system.certificate = { [unowned self] _ in signer }
		site = OwnedRuntimeHelperSite(surroundings: here)
		site.publisher = { try? OwnedRuntimePublisherIdentity.acquireLauncher(in: here).get() }
		site.support = locks; site.protected = false
		XCTAssertEqual(SecStaticCodeCreateWithPath(URL(fileURLWithPath: "/bin/sh") as CFURL, [], &code), errSecSuccess)
		installation.runtime = runtime; installation.protected = false
		installation.code = { [code] _ in code }
		installation.leaf = { [unowned self] _ in installedSigner }
		installation.validate = { _, _ in }
	}
	private func acquire() -> Lock? { Lock.acquireShared(site, installed: { OwnedRuntimeInstalledPublisher.acquire(self.installation) }) }
	private func installerMayStart() -> Bool { (try? Lock.fixtureAcquire(parent: locks, exclusive: true))?.retire() ?? false }

	func testLaunchersShareTheRuntimeAndAnInstallerWaitsForThemAll() throws {
		let first = try XCTUnwrap(acquire()), second = try XCTUnwrap(acquire())
		XCTAssertTrue(first.current() && second.current())
		XCTAssertTrue(first.permitsInstalledImages())
		XCTAssertFalse(installerMayStart())
		XCTAssertTrue(first.retire())
		XCTAssertTrue(second.current(), "the other one still holds it")
		XCTAssertFalse(installerMayStart())
		XCTAssertTrue(second.retire())
		XCTAssertTrue(installerMayStart())
		let installer = try Lock.fixtureAcquire(parent: locks, exclusive: true)
		XCTAssertNil(acquire(), "an install is under way")
		XCTAssertTrue(installer.retire())
	}

	func testOnlyTheSignerOfTheInstalledRuntimeHoldsIt() throws {
		installedSigner = Data("another".utf8)
		XCTAssertNil(acquire())
		installedSigner = nil
		XCTAssertNil(acquire(), "nothing certified is installed")
		installedSigner = signer
		let own = site.publisher
		site.publisher = { nil }
		XCTAssertNil(acquire())
		site.publisher = own
		XCTAssertEqual(unlink(locks.path + "/.runtime-service-lifecycle-lock"), 0)
		XCTAssertNil(acquire(), "a launcher never makes the file")
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: locks.path), [])
	}

	func testALauncherOrARuntimeThatChangesEndsTheHold() throws {
		let changes: [(String, () throws -> Void)] = [
			("the launcher's signer", { self.signer = Data("another".utf8) }), ("the runtime's signer", { self.installedSigner = Data("another".utf8) }),
			("a file of the runtime", { try Data().write(to: self.runtime.appendingPathComponent("extra")) }),
			("the launcher's program", { try self.launcher.writeProgram() }),
			("the launcher's folder", { XCTAssertEqual(rename(self.launcher.bundle.path, self.launcher.parent.path + "/Moved.app"), 0) }),
		]
		for (name, change) in changes {
			let held = try XCTUnwrap(acquire(), name)
			XCTAssertTrue(held.current(), name)
			try change()
			XCTAssertFalse(held.current(), name)
			XCTAssertFalse(held.permitsInstalledImages(), name)
			XCTAssertFalse(installerMayStart(), "\(name): it is still held")
			XCTAssertTrue(held.retire(), name)
			XCTAssertTrue(installerMayStart(), name)
			try launcher.remove(); try begin()
		}
	}

	/// Whatever could not be closed may still be in use: the installer keeps waiting.
	func testALockThatCouldNotCloseSomethingStaysHeld() throws {
		func opened() throws -> (Lock, [Int32]) {
			let before = openDescriptors()
			let held = try XCTUnwrap(acquire())
			return (held, openDescriptors().subtracting(before).sorted())
		}
		var lockFile = stat()
		XCTAssertEqual(lstat(locks.path + "/.runtime-service-lifecycle-lock", &lockFile), 0)
		let (first, all) = try opened()
		XCTAssertTrue(first.retire())
		XCTAssertGreaterThan(all.count, 4, "the lock, its folder, the launcher and the runtime")
		for index in all.indices {
			let (held, descriptors) = try opened()
			var value = stat()
			XCTAssertEqual(fstat(descriptors[index], &value), 0)
			XCTAssertEqual(Darwin.close(descriptors[index]), 0)
			XCTAssertFalse(held.retire(), "\(index)")
			XCTAssertFalse(held.retire(), "\(index): and says so again")
			XCTAssertEqual(installerMayStart(), value.st_ino == lockFile.st_ino, "\(index)")
			// The owner is kept for good: the test alone gives back what it still holds.
			for left in openDescriptors().subtracting(files) { XCTAssertEqual(Darwin.close(left), 0) }
			XCTAssertTrue(installerMayStart(), "\(index)")
		}
	}
}
#endif
