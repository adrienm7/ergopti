// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportStageLooksTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Stage Looks Tests
// DESCRIPTION:
// The helper looks at each number it holds before and after every use of it. How
// often is counted here for one small stage. The first look, one in the middle and
// the last one are each wrong once: a number that named something else for a single
// look is never used again.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportStageLooksTests: XCTestCase {
	private typealias Bench = VHIDReportStageBench
	private typealias System = VHIDReportStageSystem

	/// Counts the looks at one number, once it is known, and makes one of them wrong.
	private final class Looks {
		var number: Int32 = -1, count = 0, wrong = 0
		func install(_ system: System) {
			system.lookAt = { [unowned self] looked, value in
				guard looked == number else { return }
				count += 1
				if count == wrong { value.st_ino += 1 }
			}
		}
	}
	/// The number the helper itself gets for the program; the first one is that of the look at the whole stage.
	private func followProgram(_ bench: Bench, _ system: System, _ looks: Looks) {
		var opened = 0
		system.open = { name, flags in
			guard name == VHIDReportFixture.programName, flags & O_NONBLOCK != 0 else { return .usual }
			opened += 1
			if opened != 2 { return .usual }
			let folder = bench.file("MacOS")
			looks.number = Darwin.open(folder + "/" + name, flags)
			return .gives(Int(looks.number))
		}
	}
	/// The number the helper itself gets for the folder above the stage; the first one is that of the look at it.
	private func followPlace(_ bench: Bench, _ system: System, _ looks: Looks) {
		let place = Bench.state(bench.support).st_ino
		var held = 0
		system.control = { number, command, least in
			guard command == F_DUPFD_CLOEXEC, least > 0, System.inode(number) == place else { return .usual }
			held += 1
			if held != 2 { return .usual }
			looks.number = fcntl(number, F_DUPFD_CLOEXEC, Int32(least))
			return .gives(Int(looks.number))
		}
	}

	func testTheProgramIsHeldOnlyIfEachLookFindsIt() throws { try assertEachLookCounts(expected: 8, follow: followProgram) }
	func testThePlaceIsHeldOnlyIfEachLookFindsIt() throws { try assertEachLookCounts(expected: 17, follow: followPlace) }
	private func assertEachLookCounts(expected: Int, follow: @escaping (Bench, System, Looks) -> Void) throws {
		try System.run { room, system in
			for wrong in [0, 1, expected / 2, expected] {
				try Bench.with { bench in
					let looks = Looks()
					looks.wrong = wrong
					looks.install(system)
					follow(bench, system, looks)
					let (_, request, _) = try bench.fixture.meet(), stage = try bench.capture(request)
					let count = looks.count
					system.usual()
					room.equal(stage.captured(), wrong == 0, "look \(wrong)")
					if wrong == 0 { room.equal(count, expected, "looks") }
				}
			}
		}
	}

	func testThePlaceStopsTheLastRemovalAtEachLookThatDoesNotFindIt() throws {
		let expected = 9
		try System.run { room, system in
			for wrong in [0, 1, expected / 2, expected] {
				try Bench.with { bench in
					let looks = Looks()
					looks.install(system)
					self.followPlace(bench, system, looks)
					let (stage, retirement) = try bench.held()
					// Only the stage itself is left: its place is what tells where it is.
					system.removed = { if $0 == "Helper.app" { looks.count = 0; looks.wrong = wrong } }
					room.equal(stage.retire(after: retirement), wrong == 0, "look \(wrong)")
					let count = looks.count
					system.usual()
					if wrong == 0 { room.equal(count, expected, "looks") } else { room.check(!stage.retire(after: retirement), "look \(wrong): for good") }
				}
			}
		}
	}
}
#endif
