// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeServiceOutcomeTests.swift

// ==============================================================================
// MODULE: Owned Runtime Service Outcome Tests
// DESCRIPTION:
// What the first install, the repair and the keyboard daemon's start answer when
// one of their steps fails: the menu offers the next action from this answer, so
// "nothing changed" and "something is left to finish" must never be confused.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeServiceOutcomeTests: XCTestCase {
	private typealias Failure = OwnedRuntimeInstallFailure
	private typealias Install = OwnedRuntimeIdleServiceEntry
	private var asked: [String] = []

	private func services(core: Failure? = nil, daemon: Failure? = nil, retires: Bool = true, touched: Bool = false,
						  holds: Bool = false, rollsBack: Bool = false) -> OwnedRuntimeServiceSteps {
		OwnedRuntimeServiceSteps(startCore: {
			self.asked.append("core"); if let core { throw core }
			return { self.asked.append("retire"); return retires }
		}, startVirtualHID: { self.asked.append("daemon"); if let daemon { throw daemon } },
			touchedService: { touched }, holdsPlistCustody: { holds },
			rollbackUnregisteredPlist: { self.asked.append("rollback"); return rollsBack })
	}

	// ==================================
	// ===== 1.1) A repair's answer =====
	// ==================================

	private func assertRepair(_ services: OwnedRuntimeServiceSteps?, _ expected: OwnedRuntimeServiceRepairEntry.Result, _ steps: [String],
							  _ trail: [String], line: UInt = #line) throws {
		asked = []
		let observed = try capturingInstallTrail { OwnedRuntimeServiceRepairEntry.repair(with: services) }
		XCTAssertEqual(observed.result, expected, line: line)
		XCTAssertEqual(observed.trail, trail, line: line)
		XCTAssertEqual(asked, steps, line: line)
	}

	func testARepairStartsBothServicesThenLetsGo() throws {
		try assertRepair(services(), .servicesObserved, ["core", "daemon", "retire"], [])
		try assertRepair(nil, .refused, [], ["core-provision-acquire-refused"])
		try assertRepair(services(retires: false), .servicePending, ["core", "daemon", "retire"], ["retire-refused"])
	}

	func testAFailedRepairSaysWhatItLeft() throws {
		let core = ["core-start-failed-destination"], daemon = ["vhid-provision-failed-source"]
		try assertRepair(services(core: .destination), .refused, ["core"], core)
		try assertRepair(services(core: .destination, holds: true, rollsBack: true), .refused, ["core", "rollback"], core)
		try assertRepair(services(core: .destination, holds: true), .cleanupPending, ["core", "rollback"], core)
		try assertRepair(services(core: .destination, touched: true, holds: true, rollsBack: true), .servicePending, ["core"], core)
		try assertRepair(services(core: .cleanupPending, holds: true, rollsBack: true), .servicePending, ["core"],
						 ["core-start-failed-cleanupPending"])
		try assertRepair(services(daemon: .source), .refused, ["core", "daemon"], daemon)
		try assertRepair(services(daemon: .source, touched: true), .servicePending, ["core", "daemon"], daemon)
	}

	// =========================================
	// ===== 1.2) A first install's answer =====
	// =========================================

	private func assertInstall(_ expected: Install.Result, _ steps: [String], _ trail: [String], publish: Failure? = nil,
							   state: OwnedRuntimeFirstInstallOwner.State = .filesPublished, rollsBack: Bool = false,
							   services: OwnedRuntimeServiceSteps?, stage: Bool = true, line: UInt = #line) throws {
		asked = []
		let publication = Install.Publication(publish: { self.asked.append("publish"); if let publish { throw publish } },
			state: { state }, rollback: { self.asked.append("rollback files"); return rollsBack },
			services: { self.asked.append("acquire"); return services },
			retireStage: { self.asked.append("stage"); return stage })
		let observed = try capturingInstallTrail { Install.install(publication) }
		XCTAssertEqual(observed.result, expected, line: line)
		XCTAssertEqual(observed.trail, trail, line: line)
		XCTAssertEqual(asked, steps, line: line)
	}

	func testAnInstallPublishesStartsAndRemovesItsHelper() throws {
		let whole = ["publish", "acquire", "core", "daemon", "retire", "stage"]
		try assertInstall(.servicesObservedStagingRetired, whole, [], services: services())
		try assertInstall(.filesPublishedServiceCleanupPending, whole, ["retire-refused"], services: services(), stage: false)
		try assertInstall(.filesPublishedServiceCleanupPending, whole.dropLast(), ["retire-refused"], services: services(retires: false))
	}

	func testAnInstallThatStopsHalfwaySaysWhatItLeft() throws {
		try assertInstall(.refused, ["publish"], ["publish-failed-destination"], publish: .destination, state: .refused, services: nil)
		for rollsBack in [false, true] {
			try assertInstall(rollsBack ? .refused : .cleanupPending, ["publish", "rollback files"], ["publish-failed-copy"],
							  publish: .copy, state: .cleanupPending, rollsBack: rollsBack, services: nil)
		}
		try assertInstall(.cleanupPending, ["publish"], ["publish-unsettled"], state: .held, services: services())
		let pending = Install.Result.filesPublishedServiceCleanupPending
		try assertInstall(pending, ["publish", "acquire"], ["core-provision-acquire-refused"], services: nil)
		try assertInstall(pending, ["publish", "acquire", "core"], ["core-start-failed-source"], services: services(core: .source))
		try assertInstall(pending, ["publish", "acquire", "core", "daemon"], ["vhid-provision-failed-destination"],
						  services: services(daemon: .destination))
	}

	// ===================================================
	// ===== 1.3) The start of the keyboard's daemon =====
	// ===================================================

	/// - Parameter statuses: launchctl's answers, in the order it is asked.
	private func load(adopt: Bool = false, installed: Bool = true, _ statuses: [Int32], commits: Bool = true)
		throws -> (failure: Failure?, trail: [String]) {
		asked = []
		var answers = statuses
		let observed = try capturingInstallTrail { () -> Failure? in
			do {
				try OwnedRuntimeVirtualHIDProvisionOwner.load(adoptExisting: adopt, daemonInstalled: installed, launchctl: {
					self.asked.append($0[0])
					XCTAssertTrue($0.last!.contains(Identifiers.ServiceLabels.macosVirtualHid))
					return .init(status: answers.removeFirst(), bytes: Data())
				}, job: {
					self.asked.append("plist")
					return .init(prepare: { self.asked.append("prepare") }, rollback: { self.asked.append("rollback"); return true },
								 commit: { self.asked.append("commit \($0.status)"); return commits })
				})
				return nil
			} catch { return error as? Failure }
		}
		return (observed.result, observed.trail)
	}

	func testTheDaemonIsLoadedOnceItsProgramIsInstalled() throws {
		for adopt in [false, true] {
			let loaded = try load(adopt: adopt, [113, 0, 0])
			XCTAssertNil(loaded.failure)
			XCTAssertEqual(asked, ["print", "plist", "prepare", "bootstrap", "print", "commit 0"])
			let absent = try load(adopt: adopt, installed: false, [])
			XCTAssertEqual(absent.failure, .source)
			XCTAssertEqual(absent.trail, ["vhid-daemon-absent"])
			XCTAssertEqual(asked, [])
			let strange = try load(adopt: adopt, [5])
			XCTAssertEqual(strange.failure, .destination)
			XCTAssertEqual(strange.trail, ["vhid-print-status-5"])
			XCTAssertEqual(asked, ["print"])
		}
	}

	func testALoadedDaemonIsLeftAloneOnlyByARepair() throws {
		let repaired = try load(adopt: true, [0])
		XCTAssertNil(repaired.failure)
		XCTAssertEqual(repaired.trail, ["vhid-already-loaded"])
		XCTAssertEqual(asked, ["print"])
		let installed = try load([0])
		XCTAssertEqual(installed.failure, .destination)
		XCTAssertEqual(installed.trail, ["vhid-print-status-0"])
	}

	func testARefusedLoadGivesThePlistBackAndAnUnseenJobKeepsIt() throws {
		let refused = try load([113, 37])
		XCTAssertEqual(refused.failure, .cleanupPending)
		XCTAssertEqual(refused.trail, ["vhid-bootstrap-37"])
		XCTAssertEqual(asked, ["print", "plist", "prepare", "bootstrap", "rollback"])
		XCTAssertEqual(try load([113, 0, 113], commits: false).failure, .cleanupPending)
		XCTAssertEqual(asked.last, "commit 113")
	}

	func testTheDaemonsProgramBelongsToTheAdministratorAlone() {
		func program(_ mode: mode_t, owner: uid_t = 0) -> Bool {
			var value = stat()
			value.st_mode = mode
			value.st_uid = owner
			return OwnedRuntimeVirtualHIDProvisionOwner.isProtectedProgram(value)
		}
		XCTAssertTrue(program(mode_t(S_IFREG) | 0o755))
		XCTAssertFalse(program(mode_t(S_IFREG) | 0o775))
		XCTAssertFalse(program(mode_t(S_IFREG) | 0o757))
		XCTAssertFalse(program(mode_t(S_IFREG) | 0o755, owner: 501))
		XCTAssertFalse(program(mode_t(S_IFDIR) | 0o755))
		XCTAssertFalse(program(mode_t(S_IFLNK) | 0o755))
	}
}
