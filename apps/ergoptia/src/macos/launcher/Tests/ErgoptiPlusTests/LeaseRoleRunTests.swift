// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseRoleRunTests.swift

// ==============================================================================
// MODULE: Lease Role Run Tests
// DESCRIPTION:
// The real launcher as the revoker and as the inner process of a session, with
// no remapper installed: it says that it could not revoke, ends with that status,
// and the inner process survives the hang-up signal of its orphaned group while
// an order to end still ends it. Never run where a remapper is installed.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseRoleRunTests: XCTestCase {
	private let token = "00112233445566778899aabbccddeeff"
	private var names: [String] { ["ergopti_mode_\(token)", "ergopti_revoked_\(token)"] }
	private var home: URL!

	override func setUpWithError() throws {
		try XCTSkipIf([kCanonicalKarabinerCLIPath, kOwnedKarabinerCLIPath].contains { FileManager.default.isExecutableFile(atPath: $0) },
			"a remapper is installed here")
		home = FileManager.default.temporaryDirectory.appendingPathComponent("a role " + UUID().uuidString)
		try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
	}
	override func tearDownWithError() throws {
		if let home { try FileManager.default.removeItem(at: home) }
	}

	private func identity(shifted: UInt64 = 0) throws -> (device: String, inode: String) {
		var found = stat()
		XCTAssertEqual(lstat(try OwnedProgramForwardingTests.launcherExecutable().path, &found), 0)
		return (String(found.st_dev), String(UInt64(found.st_ino) + shifted))
	}
	private func environment(shifted: UInt64 = 0) throws -> [String: String] {
		let launcher = try identity(shifted: shifted)
		return [kLauncherDeviceEnvironment: launcher.device, kLauncherInodeEnvironment: launcher.inode,
			"HOME": home.path, "CFFIXED_USER_HOME": home.path]
	}

	func testTheRevokerThatCannotRevokeSaysSo() throws {
		let errors = home.appendingPathComponent("errors").path
		let role = try LauncherRoleProcess([kKarabinerLeaseRevokeFlag, kCanonicalKarabinerCLIPath] + names,
			errors: errors, changes: environment())
		defer { role.end() }
		XCTAssertEqual(role.exit(), LeaseWorkerExit.innerFailed.rawValue)
		let said = try String(contentsOfFile: errors, encoding: .utf8)
		XCTAssertTrue(said.contains("lease worker: the detached fence exhausted its budget"), said)
	}

	func testAnotherLauncherRevokesNothing() throws {
		let role = try LauncherRoleProcess([kKarabinerLeaseRevokeFlag, kCanonicalKarabinerCLIPath] + names,
			changes: environment(shifted: 1))
		defer { role.end() }
		XCTAssertEqual(role.exit(), LeaseWorkerExit.invalidArguments.rawValue)
	}

	private func inner() throws -> LauncherRoleProcess {
		let launcher = try identity()
		return try LauncherRoleProcess([kKarabinerLeaseInnerFlag, kCanonicalKarabinerCLIPath] + names + ["5", launcher.device, launcher.inode],
			socket: true, changes: environment())
	}
	/// A heartbeat whose tool is absent fails and keeps the session: it shows the process at work.
	private func beat(_ role: LauncherRoleProcess, _ number: Int, line: UInt = #line) {
		role.say("HEARTBEAT 1 \(number)\n", line: line)
		XCTAssertEqual(role.next(), "HEARTBEAT_FAILED \(number)", line: line)
	}

	func testTheInnerSurvivesAHangUpSignalAndRevokesOnStop() throws {
		let role = try inner()
		defer { role.end() }
		beat(role, 1)
		XCTAssertEqual(kill(role.process, SIGHUP), 0)
		beat(role, 2)
		role.say("STOP\n")
		XCTAssertEqual(role.next(), "FAILED \(LeaseWorkerExit.innerFailed.rawValue)")
		XCTAssertEqual(role.exit(), LeaseWorkerExit.innerFailed.rawValue)
	}

	/// The inner inherits what its parents ignore: the orders to end must end it all the same.
	func testAnOrderToEndEndsTheInnerEvenWhenItsParentIgnoredIt() throws {
		for order in [SIGTERM, SIGINT] {
			let previous = Darwin.signal(order, SIG_IGN)
			let started = Result { try inner() }
			_ = Darwin.signal(order, previous)
			let role = try started.get()
			defer { role.end() }
			beat(role, 1)
			XCTAssertEqual(kill(role.process, order), 0)
			XCTAssertEqual(role.exit(), -order, "signal \(order)")
		}
	}
}
