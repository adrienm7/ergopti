// Tests/ErgoptiPlusTests/LoginStartupWorkerTests.swift

// ==============================================================================
// MODULE: Login Startup Consent Tests
// DESCRIPTION:
// Uses inert service boundaries so no test registers a real login item.
// ==============================================================================

import ServiceManagement
import XCTest
@testable import ErgoptiPlus

final class LoginStartupWorkerTests: XCTestCase {
	func testBothExplicitDirectionsAndReadback() throws {
		var state = LoginStartupState.disabled
		var operations: [String] = []
		func toggle() throws -> LoginStartupState {
			try toggleLoginStartup(read: { state }, enable: {
				operations.append("enable"); state = .enabled
			}, disable: {
				operations.append("disable"); state = .disabled
			}, requestApproval: { operations.append("approval") })
		}
		XCTAssertEqual(try toggle(), .enabled)
		XCTAssertEqual(try toggle(), .disabled)
		XCTAssertEqual(operations, ["enable", "disable"])
	}

	func testApprovalAfterRegistrationThrowsStillOpensSettings() throws {
		var state = LoginStartupState.disabled
		var approvals = 0
		let result = try toggleLoginStartup(read: { state }, enable: {
			state = .approval
			throw NSError(domain: "fixture", code: 1)
		}, disable: { XCTFail("must not disable") }, requestApproval: { approvals += 1 })
		XCTAssertEqual(result, .approval)
		XCTAssertEqual(approvals, 1)
	}

	func testUnavailableAndRefusedServiceNeverBecomeEnabled() throws {
		XCTAssertEqual(try toggleLoginStartup(read: { .unavailable },
			enable: { XCTFail("unsupported registration") },
			disable: { XCTFail("unsupported removal") }, requestApproval: {}), .unavailable)
		XCTAssertThrowsError(try toggleLoginStartup(read: { .disabled },
			enable: { throw NSError(domain: "fixture", code: 2) },
			disable: {}, requestApproval: {}))
		XCTAssertThrowsError(try toggleLoginStartup(read: { .disabled },
			enable: {}, disable: {}, requestApproval: {}))
	}

	/// Field report 2026-12-18: an updated bundle macOS has no registration for
	/// reads `.notFound`; it must toggle into `register()`, never stop as unavailable.
	func testNotFoundRegistrationReadsDisabledAndRegistersOnToggle() throws {
		guard #available(macOS 13.0, *) else { throw XCTSkip("SMAppService needs macOS 13") }
		XCTAssertEqual(loginStartupState(.notFound), .disabled)
		XCTAssertEqual(loginStartupState(.notRegistered), .disabled)
		XCTAssertEqual(loginStartupState(.enabled), .enabled)
		XCTAssertEqual(loginStartupState(.requiresApproval), .approval)
		var status = SMAppService.Status.notFound
		var registrations = 0
		let result = try toggleLoginStartup(read: { loginStartupState(status) }, enable: {
			registrations += 1; status = .enabled
		}, disable: { XCTFail("a missing registration must not be removed") }, requestApproval: {})
		XCTAssertEqual(result, .enabled)
		XCTAssertEqual(registrations, 1)
	}
}
