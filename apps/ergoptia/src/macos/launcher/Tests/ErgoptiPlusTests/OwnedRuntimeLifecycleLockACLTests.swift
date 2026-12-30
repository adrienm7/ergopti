// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeLifecycleLockACLTests.swift

// ==============================================================================
// MODULE: Owned Runtime Lifecycle Lock ACL Tests
// DESCRIPTION:
// The lifecycle lock's file may carry no extended access list, not even one that
// only takes rights away: written with the system's own tool, on a real Mac.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeLifecycleLockACLTests: XCTestCase {
	private typealias Lock = OwnedRuntimeServiceLifecycleLock

	private func chmod(_ arguments: [String], _ path: String) throws {
		let process = Process()
		process.executableURL = URL(fileURLWithPath: "/bin/chmod")
		process.arguments = arguments + [path]
		try process.run(); process.waitUntilExit()
		XCTAssertEqual(process.terminationStatus, 0)
	}

	func testAnAccessListOnTheFileEndsTheLockUntilItIsTakenAway() throws {
		let parent = try OwnedRuntimeFixtureDirectory.create()
		defer { XCTAssertNoThrow(try FileManager.default.removeItem(at: parent)) }
		let path = parent.path + "/.runtime-service-lifecycle-lock"
		let held = try Lock.fixtureAcquire(parent: parent, exclusive: true, create: true)
		XCTAssertTrue(held.current(), "a file without any list")
		for entry in ["everyone allow write", "everyone deny delete"] {
			try chmod(["+a", entry], path)
			XCTAssertFalse(held.current(), entry)
			XCTAssertFalse(held.permitsInstalledImages(), entry)
			try chmod(["-N"], path)
			XCTAssertTrue(held.current(), "after \(entry)")
		}
		try chmod(["+a", "everyone allow write"], path)
		XCTAssertTrue(held.retire())
		XCTAssertThrowsError(try Lock.fixtureAcquire(parent: parent, exclusive: true)) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .protection)
		}
	}

	/// An install under way whose journal cannot even be looked at is still under way.
	func testAJournalThatCannotBeLookedAtForbidsTheImages() throws {
		let parent = try OwnedRuntimeFixtureDirectory.create(), journal = parent.path + "/.runtime-install-journal"
		defer { XCTAssertNoThrow(try FileManager.default.removeItem(at: parent)) }
		let held = try Lock.fixtureAcquire(parent: parent, exclusive: true, create: true)
		defer { XCTAssertTrue(held.retire()) }
		XCTAssertTrue(held.permitsInstalledImages())
		XCTAssertTrue(FileManager.default.createFile(atPath: journal, contents: nil))
		try chmod(["+a", "everyone deny readattr"], journal)
		XCTAssertFalse(held.permitsInstalledImages())
		XCTAssertFalse(held.permitsServiceProvision())
		try chmod(["-N"], journal)
	}
}
#endif
