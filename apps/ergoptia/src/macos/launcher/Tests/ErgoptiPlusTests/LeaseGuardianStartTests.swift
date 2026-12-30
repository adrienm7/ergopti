// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseGuardianStartTests.swift

// ==============================================================================
// MODULE: Lease Guardian Start Tests
// DESCRIPTION:
// A guardian that cannot hold its folder and its locks leaves at once and says
// so by its status: launchd starts another one later. It never takes the place
// of a guardian at work, and a session never takes the record of another one.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseGuardianStartTests: XCTestCase {
	private var fixture: LeaseGuardianFixture!
	private let fences = RecordedFences()

	override func setUpWithError() throws { fixture = try LeaseGuardianFixture() }
	override func tearDownWithError() throws { try fixture.removeOnceIdle() }

	/// The status of a guardian that must leave by itself; nil when it is still there after ten seconds.
	private func status() -> Int32? {
		let guardian = RemapLeaseGuardianRuntime(paths: fixture.paths, executor: fences, terminateProcess: { _ in }, generation: fixture.generation)
		let left = DispatchSemaphore(value: 0)
		var status: Int32?
		Thread.detachNewThread { status = guardian.run(); left.signal() }
		return left.wait(timeout: .now() + 10) == .success ? status : nil
	}

	func testAGuardianWithoutItsFolderLeaves() throws {
		for path in [fixture.paths.records, fixture.paths.acknowledgements] {
			try FileManager.default.removeItem(atPath: path)
			try Data("a file".utf8).write(to: URL(fileURLWithPath: path))
			XCTAssertEqual(status(), LeaseWorkerExit.guardianUnavailable.rawValue, path)
			XCTAssertEqual(FileManager.default.contents(atPath: path), Data("a file".utf8), "it is left as it is")
			try FileManager.default.removeItem(atPath: path)
			try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
		}
	}

	func testAGuardianThatFindsAnotherAtWorkLeaves() throws {
		try fixture.startGuardian()
		let before = FileManager.default.contents(atPath: fixture.paths.singletonLock)
		XCTAssertEqual(status(), LeaseWorkerExit.guardianUnavailable.rawValue)
		XCTAssertEqual(FileManager.default.contents(atPath: fixture.paths.singletonLock), before, "the state of the first one stays")
		XCTAssertTrue(fixture.gateIsFree)
		XCTAssertEqual(fences.calls, [])
	}

	/// A lock that is a link would be taken on a file somebody else chose.
	func testALockThatIsALinkIsNotTaken() throws {
		for lock in [fixture.paths.singletonLock, fixture.paths.activationGate] {
			let elsewhere = fixture.home.appendingPathComponent("elsewhere").path
			XCTAssertTrue(FileManager.default.createFile(atPath: elsewhere, contents: Data("kept".utf8)))
			XCTAssertEqual(symlink(elsewhere, lock), 0)
			XCTAssertEqual(status(), LeaseWorkerExit.guardianUnavailable.rawValue, lock)
			XCTAssertEqual(FileManager.default.contents(atPath: elsewhere), Data("kept".utf8))
			XCTAssertEqual(unlink(lock), 0)
		}
	}

	func testASessionNeverTakesTheRecordOfAnother() throws {
		try fixture.startGuardian()
		let path = fixture.paths.recordPath(token: fixture.token), files = steadyOpenFileCount()
		try Data("another session".utf8).write(to: URL(fileURLWithPath: path))
		let registration = fixture.registration(timeout: 1)
		XCTAssertFalse(registration.arm())
		XCTAssertEqual(registration.childCloseDescriptors, [])
		XCTAssertEqual(FileManager.default.contents(atPath: path), Data("another session".utf8))
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: fixture.paths.records), [URL(fileURLWithPath: path).lastPathComponent], "no half record is left")
		assertOpenFiles(comeBackTo: files, "every file is closed")
	}
}
