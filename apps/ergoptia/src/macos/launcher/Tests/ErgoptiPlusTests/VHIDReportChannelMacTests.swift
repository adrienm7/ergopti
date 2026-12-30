// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportChannelMacTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Mac Tests
// DESCRIPTION:
// Two refusals only a Mac can give: its access lists, which no mode shows, and the
// socket option it keeps for sockets.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportChannelMacTests: XCTestCase {
	/// A folder that somebody was given a right on after the removal began: its mode and its names are the same.
	func testAFolderThatWasGivenAnAccessListIsNotRemoved() throws {
		try VHIDReportStageBench.with { bench in
			let (stage, retirement) = try bench.held(), folder = bench.file("Resources")
			bench.when({ !bench.exists(folder + "/empty") }, [{
				let process = Process()
				process.executableURL = URL(fileURLWithPath: "/bin/chmod")
				process.arguments = ["+a", "everyone allow list", folder]
				do { try process.run() } catch { return XCTFail("\(error)") }
				process.waitUntilExit()
				XCTAssertEqual(process.terminationStatus, 0)
			}])
			XCTAssertFalse(stage.retire(after: retirement))
			XCTAssertTrue(bench.done)
			XCTAssertTrue(bench.exists(folder))
		}
	}

	/// A write to a side that left would end the helper, so an end that cannot be told not to is not used.
	func testWhatIsNoSocketIsNotReady() throws {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(Darwin.pipe(&ends), 0)
		defer { ends.forEach { _ = Darwin.close($0) } }
		let held = OwnedVHDReportDescriptor(ends[0])
		XCTAssertTrue(held.capture())
		XCTAssertFalse(OwnedVirtualHIDDaemonReportRequestChannel.configure(held))
	}
}
#endif
