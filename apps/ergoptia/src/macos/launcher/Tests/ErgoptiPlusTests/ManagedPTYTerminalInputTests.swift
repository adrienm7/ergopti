// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedPTYTerminalInputTests.swift

// ==============================================================================
// MODULE: Managed PTY Terminal Input Tests
// DESCRIPTION:
// The installer's role started by hand in a terminal: the end of the input that a
// person types is said only once, unlike the end of a pipe.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedPTYTerminalInputTests: XCTestCase {
	/// The end is one key: a role that asked for more would wait until its budget is over.
	func testTheEndTypedInATerminalIsTheEndOfTheRequest() {
		var master: Int32 = -1, slave: Int32 = -1
		XCTAssertEqual(openpty(&master, &slave, nil, nil, nil), 0)
		for end in [master, slave] { XCTAssertEqual(fcntl(end, F_SETFD, FD_CLOEXEC), 0) }
		var endOfInput: UInt8 = 4
		XCTAssertEqual(Darwin.write(master, &endOfInput, 1), 1)
		let saved = fcntl(STDIN_FILENO, F_DUPFD_CLOEXEC, 10)
		XCTAssertEqual(dup2(slave, STDIN_FILENO), STDIN_FILENO)
		defer {
			dup2(saved, STDIN_FILENO)
			for end in [saved, master, slave] { Darwin.close(end) }
		}
		let began = ProcessInfo.processInfo.systemUptime
		XCTAssertEqual(ManagedPTYWorker.run(arguments: ["launcher", ManagedPTYWorker.flag, "20000"]), 64)
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - began, 10)
	}
}
