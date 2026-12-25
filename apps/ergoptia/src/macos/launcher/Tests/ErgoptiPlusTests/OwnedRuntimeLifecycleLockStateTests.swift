// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeLifecycleLockStateTests.swift

// ==============================================================================
// MODULE: Owned Runtime Lifecycle Lock State Tests
// DESCRIPTION:
// The file that keeps the runtime's services and an installer apart, changed
// one attribute at a time under the lock, and which unfinished work each side
// must wait for.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeLifecycleLockStateTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private typealias Lock = OwnedRuntimeServiceLifecycleLock
	private var parent: URL!
	private var path: String { parent.path + "/.runtime-service-lifecycle-lock" }

	override func setUpWithError() throws { parent = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: parent) }

	private func acquire(exclusive: Bool = true, create: Bool = false) throws -> Lock {
		try Lock.fixtureAcquire(parent: parent, exclusive: exclusive, create: create)
	}
	private func assertRefused(_ expected: OwnedRuntimeInstallFailure, exclusive: Bool = false, create: Bool = false,
							   _ name: String = "", line: UInt = #line) {
		XCTAssertThrowsError(try acquire(exclusive: exclusive, create: create), name, line: line) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, expected, name, line: line)
		}
	}

	func testOnlyTheInstallerMakesTheFileAndEveryoneReadsIt() throws {
		let descriptor = nextFreeDescriptor()
		assertRefused(.cleanupPending, "a reader waits for an install")
		assertRefused(.cleanupPending, exclusive: true, "nothing to take")
		XCTAssertFalse(FileManager.default.fileExists(atPath: path))
		// The installer runs under a private file mask.
		let previous = umask(0o077)
		let made = try acquire(create: true)
		umask(previous)
		var attributes = stat()
		XCTAssertEqual(lstat(path, &attributes), 0)
		XCTAssertEqual(attributes.st_mode & 0o7777, 0o644)
		XCTAssertTrue(made.current())
		XCTAssertTrue(made.retire())
		XCTAssertFalse(made.current())
		XCTAssertTrue(made.retire(), "retiring twice closes nothing")
		let again = try acquire(create: true)
		XCTAssertTrue(again.current(), "an existing file is taken as it is")
		XCTAssertTrue(again.retire())
		XCTAssertEqual(nextFreeDescriptor(), descriptor)
	}

	func testAFileChangedUnderTheLockEndsIt() throws {
		let changes: [(String, (String) throws -> Void)] = [
			("another mode", { XCTAssertEqual(chmod($0, 0o600), 0) }),
			("a second name", { XCTAssertEqual(link($0, $0 + "2"), 0) }),
			("no longer empty", { try Data("x".utf8).write(to: URL(fileURLWithPath: $0)) }),
			("removed", { XCTAssertEqual(unlink($0), 0) }),
			("replaced", {
				XCTAssertEqual(rename($0, $0 + "2"), 0)
				XCTAssertTrue(FileManager.default.createFile(atPath: $0, contents: nil, attributes: [.posixPermissions: 0o644]))
			}),
			("its folder opened to others", { XCTAssertEqual(chmod(($0 as NSString).deletingLastPathComponent, 0o777), 0) }),
		]
		for (name, change) in changes {
			let held = try acquire(create: true)
			XCTAssertTrue(held.permitsInstalledImages() && held.permitsServiceProvision(), name)
			try change(path)
			XCTAssertFalse(held.current(), name)
			XCTAssertFalse(held.permitsInstalledImages(), name)
			XCTAssertFalse(held.permitsServiceProvision(), name)
			var actions: posix_spawn_file_actions_t?
			XCTAssertEqual(posix_spawn_file_actions_init(&actions), 0)
			XCTAssertThrowsError(try held.installInheritance(actions: &actions), name)
			posix_spawn_file_actions_destroy(&actions)
			XCTAssertTrue(held.retire(), name)
			XCTAssertEqual(chmod(parent.path, 0o755), 0)
			unlink(path)
			unlink(path + "2")
		}
	}

	func testAFileOfAnotherKindIsNotTheLock() throws {
		XCTAssertEqual(mkdir(path, 0o644), 0)
		assertRefused(.protection, "a folder")
		XCTAssertEqual(rmdir(path), 0)
		XCTAssertEqual(mkfifo(path, 0o644), 0)
		XCTAssertThrowsError(try acquire())
		XCTAssertEqual(unlink(path), 0)
	}

	/// A service image starts only once every unfinished transaction is over; an install only waits for its own.
	func testEachUnfinishedTransactionHoldsWhatDependsOnIt() throws {
		let held = try acquire(create: true)
		defer { XCTAssertTrue(held.retire()) }
		for (name, provision) in [("install", false), ("service", true), ("vhid-service", true), ("bootstrap", true),
								  ("maintenance", true)] {
			let ledger = parent.path + "/.runtime-\(name)-journal"
			XCTAssertEqual(symlink("absent", ledger), 0, "even a broken link is unfinished work")
			XCTAssertFalse(held.permitsInstalledImages(), name)
			XCTAssertEqual(held.permitsServiceProvision(), provision, name)
			XCTAssertEqual(unlink(ledger), 0)
			XCTAssertTrue(held.permitsInstalledImages(), name)
			XCTAssertTrue(held.permitsServiceProvision(), name)
		}
	}

	func testOnlyTheAdministratorsHelperLendsTheLock() throws {
		let held = try acquire(create: true)
		defer { XCTAssertTrue(held.retire()) }
		XCTAssertThrowsError(try held.withBootstrapStageRemoval { _ in XCTFail("not lent") }) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .principal)
		}
	}
#endif
}
