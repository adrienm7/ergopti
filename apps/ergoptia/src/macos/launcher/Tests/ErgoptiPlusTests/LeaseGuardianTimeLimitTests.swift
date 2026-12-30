// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseGuardianTimeLimitTests.swift

// ==============================================================================
// MODULE: Lease Guardian Time Limit Tests
// DESCRIPTION:
// The three waits nobody chooses a length for: a session for its guardian, the
// application for the agent it just started, and launchctl itself. Each lasts
// three seconds, since the keyboard is not remapped meanwhile. They run side by
// side, so that the test lasts as long as one.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseGuardianTimeLimitTests: XCTestCase {
	private let limit: TimeInterval = 3
	/// Less than one second late, which a limit of four seconds never is.
	private let margin: TimeInterval = 0.9

	func testEachWaitWithoutAnAnswerLastsThreeSeconds() throws {
		let fixture = try LeaseGuardianFixture()
		let identity = LeaseIdentity(cliPath: kOwnedKarabinerCLIPath, token: fixture.token, modeName: "ergopti_mode_" + fixture.token,
			revokedName: "ergopti_revoked_" + fixture.token, initialMode: kLeaseModeActive, heartbeatSeconds: 5)
		let waits: [(name: String, answered: () -> Bool)] = [
			("a session", { LeaseGuardianRegistration(identity: identity, paths: fixture.paths, activationAuthorized: { true }).arm() }),
			("the application", { waitForLegacyGuardianHealth(fixture.paths) }),
			("launchctl", { PosixGuardianLaunchctlRunner(program: "/bin/sleep").run(arguments: ["30"]) })
		]
		var lasted = [TimeInterval](repeating: 0, count: waits.count), answers = [Bool](repeating: true, count: waits.count)
		let lock = NSLock(), done = DispatchGroup()
		for (index, wait) in waits.enumerated() {
			done.enter()
			Thread.detachNewThread {
				let began = ProcessInfo.processInfo.systemUptime
				let answered = wait.answered(), took = ProcessInfo.processInfo.systemUptime - began
				lock.lock()
				lasted[index] = took
				answers[index] = answered
				lock.unlock()
				done.leave()
			}
		}
		XCTAssertEqual(done.wait(timeout: .now() + 20), .success)
		lock.lock()
		defer { lock.unlock() }
		for (index, wait) in waits.enumerated() {
			XCTAssertFalse(answers[index], wait.name)
			XCTAssertGreaterThanOrEqual(lasted[index], limit, wait.name)
			XCTAssertLessThan(lasted[index], limit + margin, wait.name)
		}
		try fixture.remove()
	}

	/// launchd reads only files of that suffix, and the application is packaged with this one.
	func testTheAgentsFileIsNamedAfterItsLabel() {
		XCTAssertEqual(kRemapGuardianPlistName, kRemapGuardianLabel + ".plist")
	}
}
