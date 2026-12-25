// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeWholeInstallTests.swift

// ==============================================================================
// MODULE: Owned Runtime Whole Install Tests
// DESCRIPTION:
// The administrator's helper from its first check to its last: it publishes the
// runtime, starts its two services and removes itself, or stops at one step and
// says which. The repair of an installed runtime goes the same way.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeWholeInstallTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private typealias Fixture = OwnedRuntimeHelperFixture
	private typealias Install = OwnedRuntimeIdleServiceEntry
	private var fixture: Fixture!
	private var files = 0
	private let lock = ".runtime-service-lifecycle-lock"
	private let coreLedger = ".runtime-service-journal"

	override func setUpWithError() throws { files = steadyOpenFileCount(); fixture = try Fixture() }
	override func tearDownWithError() throws {
		try fixture.remove(); fixture = nil
		assertOpenFiles(comeBackTo: files, "every file the helper held is closed")
	}
	private func install() throws -> (result: Install.Result, trail: [String]) {
		try capturingInstallTrail { Install.runFirstInstallation(fixture.site, place: fixture.place()) }
	}
	private func repair() throws -> (result: OwnedRuntimeServiceRepairEntry.Result, trail: [String]) {
		try capturingInstallTrail { OwnedRuntimeServiceRepairEntry.run(fixture.site) }
	}

	func testAWholeInstallPublishesStartsAndRemovesItself() throws {
		let (result, trail) = try install()
		XCTAssertEqual(result, .servicesObservedStagingRetired)
		XCTAssertEqual(trail, [])
		XCTAssertEqual(try fixture.contents(fixture.support), [lock, "RemapRuntime", "Runtime"])
		XCTAssertEqual(try fixture.contents(fixture.runtime), [Fixture.coreName + ".app", "licence"])
		XCTAssertEqual(try fixture.contents(fixture.services), [Fixture.corePlist, Fixture.daemonPlist].sorted())
		XCTAssertEqual(try Data(contentsOf: fixture.services.appendingPathComponent(Fixture.corePlist)), try OwnedRuntimeCoreProvisionOwner.fixturePlist())
		XCTAssertEqual(try Data(contentsOf: fixture.services.appendingPathComponent(Fixture.daemonPlist)), try OwnedRuntimeVirtualHIDProvisionOwner.jobBytes())
		XCTAssertEqual(fixture.loaded, [Fixture.coreTarget, Fixture.daemonTarget])
		XCTAssertEqual(kill(try XCTUnwrap(fixture.core), 0), 0, "the Core stays when its installer leaves")
		XCTAssertEqual(fixture.asked.first, "print " + Fixture.coreTarget)
		XCTAssertEqual(fixture.asked.filter { !$0.hasPrefix("print") },
					   ["bootstrap system /Library/LaunchDaemons/" + Fixture.corePlist, "kickstart " + Fixture.coreTarget,
						"bootstrap system /Library/LaunchDaemons/" + Fixture.daemonPlist])
	}

	// =============================================
	// ===== 1.1) What is lost along the way =====
	// =============================================

	/// The commands that change something in launchd.
	private var actions: [String] { fixture.asked.filter { !$0.hasPrefix("print") }.map { String($0.prefix { $0 != " " }) } }

	private func renew() throws { try fixture.remove(); fixture = try Fixture() }

	/// Whatever is lost while launchd answers, nothing more is asked of launchd and the install says it is unfinished.
	func testALossDuringTheInstallStopsItWhereItIs() throws {
		let moments = [("print " + Fixture.coreTarget, 0), ("bootstrap", 1), ("kickstart", 2)]
		for index in 0..<fixture.losses().count {
			for (moment, done) in moments {
				try renew()
				let loss = fixture.losses()[index], name = "\(loss.name) at \(moment)"
				var lost = false
				fixture.instead = { arguments in
					if !lost && arguments.joined(separator: " ").hasPrefix(moment) { lost = true; try loss.lose() }
					return nil
				}
				let (result, trail) = try install()
				XCTAssertTrue(lost, name)
				XCTAssertEqual(result, .filesPublishedServiceCleanupPending, name)
				XCTAssertEqual(actions, Array(["bootstrap", "kickstart"].prefix(done)), name)
				XCTAssertTrue(trail.last?.hasPrefix("core-start-failed-") == true, "\(name) \(trail)")
				XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.helper.path), name)
			}
		}
	}

	/// The same, before the files are published: nothing stays but the lock, and the helper refuses.
	func testALossBeforeThePublicationLeavesNothing() throws {
		for index in 0..<fixture.losses().count {
			try renew()
			let loss = fixture.losses()[index]
			guard loss.name != "a file of the runtime" else { continue }
			var place = fixture.place()
			let create = place.createJournal
			place.createJournal = { try? loss.lose(); return create() }
			let (result, _) = try capturingInstallTrail { Install.runFirstInstallation(fixture.site, place: place) }
			XCTAssertNotEqual(result, .servicesObservedStagingRetired, loss.name)
			XCTAssertEqual(actions, [], loss.name)
			XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.runtime.path), loss.name)
			XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.helper.path), loss.name)
		}
	}

	func testALaunchdThatRefusesIsNamed() throws {
		let cases: [(String, Int32, String, Int)] = [
			("print " + Fixture.coreTarget, 0, "core-print-0", 0), ("print " + Fixture.coreTarget, 1, "core-print-1", 0),
			("bootstrap system /Library/LaunchDaemons/" + Fixture.corePlist, 5, "core-bootstrap-5", 1), ("kickstart", 3, "core-kickstart-3", 2),
			("print " + Fixture.daemonTarget, 0, "vhid-print-status-0", 2), ("bootstrap system /Library/LaunchDaemons/" + Fixture.daemonPlist, 5, "vhid-bootstrap-5", 3)]
		for (command, status, note, count) in cases {
			try renew()
			fixture.instead = { $0.joined(separator: " ").hasPrefix(command) ? .init(status: status, bytes: Data()) : nil }
			let (result, trail) = try install()
			XCTAssertEqual(result, .filesPublishedServiceCleanupPending, note)
			XCTAssertTrue(trail.contains(note), "\(note) \(trail)")
			XCTAssertEqual(actions.count, count, note)
			XCTAssertEqual(try fixture.contents(fixture.services).contains(Fixture.daemonPlist), false, note)
		}
	}

	func testAMacWithoutTheKeyboardDaemonKeepsItsRunningCore() throws {
		fixture.site.daemonInstalled = { false }
		let (result, trail) = try install()
		XCTAssertEqual(result, .filesPublishedServiceCleanupPending)
		XCTAssertTrue(trail.contains("vhid-daemon-absent"), "\(trail)")
		XCTAssertEqual(actions, ["bootstrap", "kickstart"])
		XCTAssertFalse(try fixture.contents(fixture.support).contains(coreLedger), "the Core's own start is complete")
	}

	// =======================
	// ===== 1.2) Repair =====
	// =======================

	func testARepairStartsWhatIsNotRunning() throws {
		try fixture.writeInstalled()
		let (result, trail) = try repair()
		XCTAssertEqual(result, .servicesObserved)
		XCTAssertEqual(trail, [])
		XCTAssertEqual(actions, ["bootstrap", "kickstart", "bootstrap"])
		XCTAssertEqual(try fixture.contents(fixture.services), [Fixture.corePlist, Fixture.daemonPlist].sorted())
		fixture.forgetAsked()
		let (again, notes) = try repair()
		XCTAssertEqual(again, .servicesObserved)
		XCTAssertEqual(notes, ["core-already-loaded", "vhid-already-loaded"])
		XCTAssertEqual(actions, [], "what runs is left alone")
	}

	func testARepairWithNothingInstalledIsRefused() throws {
		let (result, trail) = try repair()
		XCTAssertEqual(result, .refused)
		XCTAssertTrue(trail.contains { $0.hasPrefix("core-provision-trees-") }, "\(trail)")
		XCTAssertEqual(trail.last, "core-provision-acquire-refused")
		XCTAssertEqual(fixture.asked, [])
	}

	func testARepairOfAServiceFileOfSomeoneElseLeavesIt() throws {
		try fixture.writeInstalled()
		let plist = fixture.services.appendingPathComponent(Fixture.corePlist)
		try Data("mine".utf8).write(to: plist)
		let (result, _) = try repair()
		XCTAssertEqual(result, .refused)
		XCTAssertEqual(actions, [])
		XCTAssertEqual(try Data(contentsOf: plist), Data("mine".utf8))
		XCTAssertFalse(try fixture.contents(fixture.support).contains(coreLedger))
	}

	/// The Core never starts over a system configuration that this product did not write; the service file is given back.
	func testAConfigurationOfTheSystemKeepsTheCoreStopped() throws {
		try fixture.writeInstalled()
		try Fixture.write("{}", to: fixture.support.appendingPathComponent("RemapRuntime/config/core.json"))
		let (result, _) = try repair()
		XCTAssertEqual(result, .refused)
		XCTAssertEqual(actions, [])
		XCTAssertEqual(try fixture.contents(fixture.services), [Fixture.corePlist])
		XCTAssertFalse(try fixture.contents(fixture.support).contains(coreLedger))
	}
#endif
}
