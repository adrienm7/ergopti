// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportMainPromptTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Main Prompt Tests
// DESCRIPTION:
// The script that opens the administrator prompt is really run by the system, and
// its error is what the launcher is told: tried with scripts that open no prompt.
// Only a Mac runs AppleScript.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportMainPromptTests: XCTestCase {
	private let system = OwnedVirtualHIDDaemonReportMainOperation.System()

	/// The script is run, and its error is the answer: this is how a closed password prompt is known.
	func testTheScriptIsRunAndItsErrorIsTheAnswer() throws {
		let refused = try XCTUnwrap(system.prompt("error \"no\" number 42"))
		XCTAssertEqual(refused()?[NSAppleScript.errorNumber] as? Int, 42)
		let closed = try XCTUnwrap(system.prompt("error number -128"))
		XCTAssertEqual(closed()?[NSAppleScript.errorNumber] as? Int, -128)
		XCTAssertNil(try XCTUnwrap(system.prompt("return 1"))())
	}
}
#endif
