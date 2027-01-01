// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCoreStartTests.swift

// ==============================================================================
// MODULE: Owned Runtime Core Start Tests
// DESCRIPTION:
// The order in which an install or a repair starts the Core service. Each step
// fails in turn, and what was asked before, and whether launchd was touched,
// decides what the user is left with.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCoreStartTests: XCTestCase {
	private enum Step: Error { case verify }
	/// A computer that answers as told and records everything asked of it.
	private final class Machine {
		var asked: [String] = []
		var statuses: [String: Int32] = ["print": 113, "bootstrap": 0, "kickstart": 0]
		var verifyFailsAt = 0, configurationAppearsAt = 0, custodyLostAt = 0
		var observedAfter = 1, commits = true, clock: TimeInterval = 100
		private var counts: [String: Int] = [:]
		func count(_ name: String) -> Int { counts[name, default: 0] += 1; return counts[name]! }

		func start() -> OwnedRuntimeCoreStart<String> {
			var start = OwnedRuntimeCoreStart<String>(target: "system/core",
				verify: { if self.count("verify") == self.verifyFailsAt { throw Step.verify } },
				prepareCustody: { self.asked.append($0 ? "adopt" : "create") },
				prepareDirectories: { self.asked.append("folders") },
				configurationAbsent: { self.count("configuration") != self.configurationAppearsAt },
				custodyCurrent: { self.count("custody") != self.custodyLostAt },
				touch: { self.asked.append("touch") },
				observe: { self.count("observe") >= self.observedAfter ? "core" : nil },
				commit: { self.asked.append("commit " + $0); return self.commits })
			start.run = { arguments in
				self.asked.append(arguments.joined(separator: " ")); return self.statuses[arguments[0]]!
			}
			start.uptime = { self.clock }
			start.pause = { self.asked.append("pause"); self.clock += 1 }
			return start
		}
	}

	private let bootstrap = "bootstrap system /Library/LaunchDaemons/\(Identifiers.ServiceLabels.macosCore).plist"
	private var whole: [String] { ["print system/core", "create", "folders", "touch", bootstrap, "kickstart system/core", "commit core"] }

	private func refusal(_ machine: Machine, repair: Bool = false, line: UInt = #line) throws -> (OwnedRuntimeInstallFailure?, [String]) {
		var failure: OwnedRuntimeInstallFailure?
		let trail = try capturingInstallTrail {
			XCTAssertThrowsError(try repair ? machine.start().repair() : machine.start().provision(), line: line) {
				failure = $0 as? OwnedRuntimeInstallFailure
			}
		}.trail
		return (failure, trail)
	}

	func testAnInstallAndARepairAskTheSameStepsInOrder() throws {
		var machine = Machine()
		XCTAssertEqual(try machine.start().provision(), "core")
		XCTAssertEqual(machine.asked, whole)
		machine = Machine()
		XCTAssertEqual(try machine.start().repair(), "core")
		XCTAssertEqual(machine.asked, whole.map { $0 == "create" ? "adopt" : $0 })
	}

	func testALoadedCoreIsRefusedByAnInstallAndLeftAloneByARepair() throws {
		var machine = Machine()
		machine.statuses["print"] = 0
		var (failure, trail) = try refusal(machine)
		XCTAssertEqual(failure, .destination)
		XCTAssertEqual(trail, ["core-print-0"])
		let repaired = try capturingInstallTrail { try machine.start().repair() }
		XCTAssertNil(repaired.result)
		XCTAssertEqual(repaired.trail, ["core-already-loaded"])
		XCTAssertEqual(machine.asked, ["print system/core", "print system/core"])
		for repair in [false, true] {
			machine = Machine()
			machine.statuses["print"] = 5
			(failure, trail) = try refusal(machine, repair: repair)
			XCTAssertEqual(failure, .destination)
			XCTAssertEqual(trail, ["core-print-5"])
			XCTAssertEqual(machine.asked, ["print system/core"])
		}
	}

	/// The job runs at load, so launchd may have started it before it is asked to.
	func testACoreTheLoadAlreadyStartedIsStarted() throws {
		let machine = Machine()
		machine.statuses["kickstart"] = EALREADY
		XCTAssertEqual(try machine.start().provision(), "core")
		XCTAssertEqual(machine.asked, whole)
	}

	/// A Mac's EALREADY is 37, which is no refusal of a kickstart: this one is an input or output error everywhere.
	func testEachRefusalOfLaunchdIsNamedAndLeavesDebt() throws {
		for (step, asked) in [("bootstrap", 5), ("kickstart", 6)] {
			let machine = Machine()
			machine.statuses[step] = EIO
			let (failure, trail) = try refusal(machine)
			XCTAssertEqual(failure, .cleanupPending)
			XCTAssertEqual(trail, ["core-\(step)-\(EIO)"])
			XCTAssertEqual(machine.asked, Array(whole.prefix(asked)))
		}
	}

	/// The Core never starts over a configuration found on the way, whoever wrote it.
	func testAConfigurationFoundBeforeOrAfterTheLoadStopsTheStart() throws {
		for (moment, asked) in [(1, 3), (2, 5)] {
			let machine = Machine()
			machine.configurationAppearsAt = moment
			XCTAssertEqual(try refusal(machine).0, .source)
			XCTAssertEqual(machine.asked, Array(whole.prefix(asked)))
		}
	}

	func testAPlistChangedOnTheWayStopsTheStart() throws {
		for (moment, asked) in [(1, 3), (2, 5), (3, 6)] {
			let machine = Machine()
			machine.custodyLostAt = moment
			XCTAssertEqual(try refusal(machine).0, .cleanupPending)
			XCTAssertEqual(machine.asked, Array(whole.prefix(asked)))
		}
	}

	func testTheRightToInstallIsCheckedAgainBeforeEachStep() throws {
		for (moment, asked) in [(1, 0), (2, 3), (3, 5), (4, 6)] {
			for repair in [false, true] {
				let machine = Machine()
				machine.verifyFailsAt = moment
				XCTAssertThrowsError(try repair ? machine.start().repair() : machine.start().provision()) { XCTAssertTrue($0 is Step) }
				XCTAssertEqual(machine.asked.count, asked, "\(moment)")
			}
		}
	}

	func testTheCoreIsAwaitedTenSecondsThenGivenUp() throws {
		var machine = Machine()
		machine.observedAfter = 11
		XCTAssertEqual(try machine.start().provision(), "core")
		XCTAssertEqual(machine.asked.filter { $0 == "pause" }.count, 10, "seen at the last moment")
		machine = Machine()
		machine.observedAfter = 12
		let (failure, trail) = try refusal(machine)
		XCTAssertEqual(failure, .cleanupPending)
		XCTAssertEqual(trail, ["core-observation-timeout"])
		XCTAssertEqual(machine.asked.filter { $0 == "pause" }.count, 10)
		XCTAssertFalse(machine.asked.contains("commit core"))
	}

	func testACoreThatCannotBeRecordedIsNotAStartedCore() throws {
		let machine = Machine()
		machine.commits = false
		XCTAssertEqual(try refusal(machine).0, .cleanupPending)
		XCTAssertEqual(machine.asked, whole)
	}
}
