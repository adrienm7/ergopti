// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LauncherReportRoleTests.swift

// ==============================================================================
// MODULE: Launcher Report Role Tests
// DESCRIPTION:
// The request for a report on the keyboard driver, asked of the real program: a
// build of the tests is not the signed application, so it ends by itself with the
// status the driver reads, before any prompt and without starting the interface.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LauncherReportRoleTests: XCTestCase {
	func testAnUnsignedBuildAnswersThatNoReportIsAvailable() throws {
		let role = try LauncherRoleProcess(["--request-virtual-hid-daemon-report"], errors: "/dev/null")
		defer { role.end() }
		role.hangUp()
		XCTAssertEqual(role.rest(), [])
		XCTAssertEqual(role.exit(), 75)
	}
}
#endif
