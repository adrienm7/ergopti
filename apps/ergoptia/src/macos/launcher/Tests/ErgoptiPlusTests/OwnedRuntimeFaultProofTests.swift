// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeFaultProofTests.swift

// ==============================================================================
// MODULE: Owned Runtime Fault Proof Tests
// DESCRIPTION:
// Faults the launcher had, each said as what should happen. Most of them first
// show that the same work without the trouble ends well, so that what turns red is
// the trouble and not the test.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeFaultProofTests: XCTestCase {
	private typealias Desk = VHIDReportMainDesk
	private struct Refused: Error {}

	/// A copy that cannot begin gives its numbers back once: a number given back twice closes the file of whoever got it meanwhile.
	func testACopyThatCannotBeginClosesNobodyElsesFile() throws {
		for refused in [false, true] {
			let parent = try OwnedRuntimeFixtureDirectory.create()
			defer { try? FileManager.default.removeItem(at: parent) }
			try AdministratorRoom.run(as: .sameUser) { room in
				var watching = false, taken: Set<Int32> = [], struck: [Int32] = []
				room.answers([.close]) { _, arguments in
					let number = Int32(truncatingIfNeeded: arguments[0])
					guard watching else { return .usual }
					if taken.contains(number) { struck.append(number); return .usual }
					// Given back: another thread opens a file at once, and gets this very number.
					Darwin.close(number)
					let other = Darwin.open("/dev/null", O_RDONLY | O_CLOEXEC)
					if other != number { dup2(other, number); Darwin.close(other) }
					taken.insert(number)
					return .gives(0)
				}
				do {
					let scratch = try OwnedRuntimeInstallScratch(destination: parent.appendingPathComponent("Copy"), protected: false, afterCreation: { _, _ in
						if refused { watching = true; throw Refused() }
					})
					watching = true
					withExtendedLifetime(scratch) {}
				} catch is Refused {}
				watching = false
				room.check(!taken.isEmpty, "refused: \(refused), its numbers were given back")
				room.equal(struck, [], "refused: \(refused), files of others it closed")
			}
		}
	}
}
#endif
