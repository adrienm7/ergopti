// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseRoleHabitTests.swift

// ==============================================================================
// MODULE: Lease Role Habit Tests
// DESCRIPTION:
// The real launcher in the roles of a keyboard session, started by a parent with
// habits of its own: signals it ignores, an output nobody reads, a control socket
// it forgot. Each role takes its own habits, and the journal says what failed
// unless a test asked for silence. Never run where a remapper is installed.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseRoleHabitTests: XCTestCase {
	private let token = "00112233445566778899aabbccddeeff"
	private var names: [String] { ["ergopti_mode_\(token)", "ergopti_revoked_\(token)"] }
	private var home: URL!

	override func setUpWithError() throws {
		try XCTSkipIf([kCanonicalKarabinerCLIPath, kOwnedKarabinerCLIPath].contains { FileManager.default.isExecutableFile(atPath: $0) },
			"a remapper is installed here")
		home = FileManager.default.temporaryDirectory.appendingPathComponent("a habit " + UUID().uuidString)
		try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
	}
	override func tearDownWithError() throws { if let home { try FileManager.default.removeItem(at: home) } }

	private func identity() throws -> (device: String, inode: String) {
		var found = stat()
		XCTAssertEqual(lstat(try OwnedProgramForwardingTests.launcherExecutable().path, &found), 0)
		return (String(found.st_dev), String(found.st_ino))
	}
	private func environment(_ more: [String: String] = [:]) throws -> [String: String] {
		let launcher = try identity()
		return [kLauncherDeviceEnvironment: launcher.device, kLauncherInodeEnvironment: launcher.inode,
			"HOME": home.path, "CFFIXED_USER_HOME": home.path].merging(more) { $1 }
	}
	private func revoker(errors: String? = nil, _ more: [String: String] = [:]) throws -> LauncherRoleProcess {
		try LauncherRoleProcess([kKarabinerLeaseRevokeFlag, kCanonicalKarabinerCLIPath] + names, errors: errors ?? home.path + "/errors",
			changes: environment(more))
	}
	private var journal: String {
		(try? String(contentsOfFile: home.path + "/" + kMacOSLogsHomeRelativePath + "/" + kLauncherLogFileName, encoding: .utf8)) ?? ""
	}

	// ===== What it leaves in the journal =====

	func testARevocationThatFailsIsInTheJournal() throws {
		let role = try revoker()
		defer { role.end() }
		XCTAssertEqual(role.exit(), LeaseWorkerExit.innerFailed.rawValue)
		XCTAssertTrue(journal.contains("remap lease fence transport failed (spawn failed with errno \(ENOENT)); retrying exact revocation."), journal)
		XCTAssertTrue(journal.contains("remap lease worker exhausted its bounded fence recovery"), journal)
	}

	func testARunOfTheTestsLeavesTheJournalAlone() throws {
		let role = try revoker(["XCTestConfigurationFilePath": "a test"])
		defer { role.end() }
		XCTAssertEqual(role.exit(), LeaseWorkerExit.innerFailed.rawValue)
		XCTAssertEqual(journal, "")
	}

	// ===== The habits it takes =====

	/// The driver may be asked to leave while the keyboard is being given back: the revoker finishes first.
	func testTheRevokerFinishesWhateverItIsAsked() throws {
		for order in [SIGHUP, SIGINT, SIGTERM] {
			try? FileManager.default.removeItem(atPath: home.path + "/Library")
			let role = try revoker()
			defer { role.end() }
			LeaseGuardianFixture.until("it is at work") { !self.journal.isEmpty }
			XCTAssertEqual(kill(role.process, order), 0)
			XCTAssertEqual(role.exit(), LeaseWorkerExit.innerFailed.rawValue, "signal \(order)")
		}
	}

	func testTheRevokerFinishesThoughNobodyReadsIt() throws {
		let errors = home.path + "/unread"
		XCTAssertEqual(mkfifo(errors, 0o600), 0)
		let reader = Darwin.open(errors, O_RDWR | O_NONBLOCK | O_CLOEXEC)
		XCTAssertGreaterThanOrEqual(reader, 0)
		let role = try Result { try revoker(errors: errors) }.get()
		defer { role.end() }
		Darwin.close(reader)
		XCTAssertEqual(role.exit(), LeaseWorkerExit.innerFailed.rawValue)
	}

	/// A parent that has its children collected for it would hide how the keyboard tool ended.
	func testTheInnerSeesHowItsToolEndedWhateverItsParentDid() throws {
		let previous = Darwin.signal(SIGCHLD, SIG_IGN)
		let started = Result { try LauncherRoleProcess([kPOSIXTestHelperFlag, "lease-inner-silence"], socket: true, changes: environment()) }
		_ = Darwin.signal(SIGCHLD, previous)
		let role = try started.get()
		defer { role.end() }
		role.say("ACTIVATE 1\n")
		XCTAssertEqual(role.next(), "READY 1")
		role.say("STOP\n")
		XCTAssertEqual(role.next(), "FENCED")
		XCTAssertEqual(role.exit(), LeaseWorkerExit.success.rawValue)
	}

	func testAnInnerWithoutItsSocketIsRefused() throws {
		let launcher = try identity()
		let role = try LauncherRoleProcess([kKarabinerLeaseInnerFlag, kCanonicalKarabinerCLIPath] + names + ["5", launcher.device, launcher.inode],
			withoutControl: true, changes: environment())
		defer { role.end() }
		XCTAssertEqual(role.exit(), LeaseWorkerExit.invalidArguments.rawValue)
	}

	// ===== The guardian =====

	/// Starts the real guardian in the private home from a parent that ignores every order to leave.
	private func guardian() throws -> LauncherRoleProcess {
		let orders = [SIGINT, SIGTERM], previous = orders.map { Darwin.signal($0, SIG_IGN) }
		let started = Result { try LauncherRoleProcess([kKarabinerLeaseGuardianFlag], changes: environment()) }
		for (order, former) in zip(orders, previous) { _ = Darwin.signal(order, former) }
		let role = try started.get(), lock = LeaseGuardianPaths(homeDirectory: home.path).singletonLock
		LeaseGuardianFixture.until("it is there") {
			String(decoding: FileManager.default.contents(atPath: lock) ?? Data(), as: UTF8.self).contains(LeaseGuardianSingletonState.active.rawValue)
		}
		return role
	}

	func testTheGuardianSurvivesAHangUpAndLeavesWhenAsked() throws {
		let role = try guardian()
		defer { role.end() }
		LeaseGuardianFixture.until("it listens") { self.journal.contains("singleton armed and durable records scanned") }
		XCTAssertEqual(kill(role.process, SIGHUP), 0)
		usleep(LauncherTimings.testGuardianSettle.microseconds)
		XCTAssertEqual(kill(role.process, SIGTERM), 0)
		XCTAssertEqual(role.exit(), LeaseWorkerExit.success.rawValue)
	}

	func testAnInterruptionEndsTheGuardian() throws {
		let role = try guardian()
		defer { role.end() }
		XCTAssertEqual(kill(role.process, SIGINT), 0)
		XCTAssertEqual(role.exit(), -SIGINT)
	}
}
