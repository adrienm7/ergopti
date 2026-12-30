// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseRoleRefusalTests.swift

// ==============================================================================
// MODULE: Lease Role Refusal Tests
// DESCRIPTION:
// The real launcher started in each role of the remap service. A role that is not
// asked by this very launcher, or not in its exact words, says nothing, starts
// nothing and ends with the status of a wrong request.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseRoleRefusalTests: XCTestCase {
	private let token = "00112233445566778899aabbccddeeff"
	private var names: [String] { ["ergopti_mode_\(token)", "ergopti_revoked_\(token)"] }

	/// What the program names itself by when its own launcher starts it.
	private func identity(shifted: UInt64 = 0) throws -> [String: String] {
		var found = stat()
		XCTAssertEqual(lstat(try OwnedProgramForwardingTests.launcherExecutable().path, &found), 0)
		return ["ERGOPTI_LAUNCHER_DEVICE": String(found.st_dev), "ERGOPTI_LAUNCHER_INODE": String(UInt64(found.st_ino) + shifted)]
	}
	private func ends(_ arguments: [String], _ environment: [String: String], line: UInt = #line) throws -> [String] {
		let role = try LauncherRoleProcess(arguments, changes: environment)
		defer { role.end() }
		role.hangUp()
		let said = role.rest()
		XCTAssertEqual(role.exit(), LeaseWorkerExit.invalidArguments.rawValue, arguments.joined(separator: " "), line: line)
		return said
	}

	func testARoleInOtherWordsIsRefused() throws {
		let own = try identity(), cli = "/usr/bin/true"
		// One typed step at a time: Apple's compiler gives up on the whole list as one expression.
		let session: [String] = [cli] + names
		var requests: [[String]] = [[kKarabinerLeaseWorkerFlag], [kKarabinerLeaseRevokeFlag], [kKarabinerLeaseInnerFlag]]
		for flag in [kRemapGuardianStatusFlag, kRegisterRemapGuardianFlag, kUnregisterRemapGuardianFlag, kOpenRemapGuardianSettingsFlag,
			kKarabinerLeaseGuardianFlag] { requests.append([flag, "more"]) }
		requests.append([kKarabinerLeaseWorkerFlag] + session + ["1", "5"])
		requests.append([kKarabinerLeaseRevokeFlag] + session)
		requests.append([kKarabinerLeaseInnerFlag] + session + ["1", "5", "2"])
		for request in requests { XCTAssertEqual(try ends(request, own), [], request.joined(separator: " ")) }
	}

	/// Another copy of the application must not touch the service of this one.
	func testAnotherLauncherIsRefused() throws {
		for flag in [kRemapGuardianStatusFlag, kRegisterRemapGuardianFlag, kUnregisterRemapGuardianFlag, kOpenRemapGuardianSettingsFlag] {
			XCTAssertEqual(try ends([flag], identity(shifted: 1)), [], flag)
			XCTAssertEqual(try ends([flag], ["ERGOPTI_LAUNCHER_DEVICE": "", "ERGOPTI_LAUNCHER_INODE": ""]), [], "\(flag) unnamed")
		}
	}
}
