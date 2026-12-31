// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallProgramTests.swift

// ==============================================================================
// MODULE: Owned Runtime Install Program Tests
// DESCRIPTION:
// The program the administrator's shell receives, word for word around the
// helper, the hashes it demands, and what the launcher and the helper say of
// themselves in the log and in a crash report.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

/// The name of the queue that runs the caller, as a crash report gives it.
@_silgen_name("dispatch_queue_get_label")
private func queueLabel(_ queue: OpaquePointer?) -> UnsafePointer<CChar>

final class OwnedRuntimeInstallProgramTests: XCTestCase {
	private typealias Operation = OwnedRuntimeInstallMainOperation
	private var launcher: OwnedRuntimePublisherFixture!
	private var system = OwnedRuntimeInstallMainOperation.System()
	private var asked: [String] = [], logged: [String] = []
	private var helper: URL { launcher.parent.appendingPathComponent("Downloaded.app") }

	override func setUpWithError() throws {
		launcher = try OwnedRuntimePublisherFixture()
		let program = helper.appendingPathComponent("Contents/MacOS/\(Identifiers.App.name)-Runtime-Installer")
		try FileManager.default.createDirectory(at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
		try OwnedRuntimeImageFixture().data().write(to: program)
		var fields = OwnedRuntimePublisherFixture.fields(Identifiers.SigningIds.runtimeInstaller, program: program)
		fields[kSecCodeInfoCdHashes as String] = [Data(repeating: 7, count: 32)]
		fields[kSecCodeInfoUnique as String] = Data(repeating: 9, count: 20)
		let whole = try code("/bin/sh"), helper = helper
		system.surroundings = launcher.surroundings()
		let own = system.surroundings.system
		system.surroundings.system.information = { $0 === whole ? (errSecSuccess, fields) : own.information($0) }
		system.helper = { .success(helper) }
		system.daemonInstalled = { true }
		system.staleRuntimeProgram = { "stale-step; " }
		// A helper of one architecture: the whole file is its slice.
		system.code = { $1 == "x86_64" ? nil : whole }
		system.prompt = { [unowned self] script in { self.asked.append(script); return ("", nil) } }
		system.write = { _ in }
		system.log = { [unowned self] in logged.append($0) }
	}
	override func tearDownWithError() throws { try launcher?.remove(); launcher = nil; system = .init() }

	private func code(_ path: String) throws -> SecStaticCode {
		var code: SecStaticCode?
		XCTAssertEqual(SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code), errSecSuccess)
		return try XCTUnwrap(code)
	}
	private func run(_ flag: String) throws -> Int32 {
		let system = system
		return try offMainThread { Operation.run(arguments: ["launcher", flag], system: system) }
	}

	func testEachTransactionIsAskedByItsOwnOption() {
		for mode in [Operation.Mode.install, .repair] { XCTAssertEqual(Operation.mode(arguments: ["launcher", mode.flag]), mode) }
		XCTAssertNotEqual(Operation.Mode.install.flag, Operation.Mode.repair.flag)
		for flag in [Operation.flag, Operation.repairFlag] { XCTAssertNil(Operation.mode(arguments: ["launcher", flag, "more"])) }
	}

	/// The last line a helper prints ends with one of these words; the launcher takes the first two of each as done.
	func testTheLauncherKnowsEachAnswerOfAHelper() {
		typealias Install = OwnedRuntimeIdleServiceEntry.Result
		typealias Repair = OwnedRuntimeServiceRepairEntry.Result
		let installed: [Install] = [.servicesObservedStagingRetired, .filesPublishedServiceCleanupPending]
		let repaired: [Repair] = [.servicesObserved, .servicePending]
		XCTAssertEqual(installed.map(\.rawValue), ["files-published-services-observed-staging-retired", "files-published-service-cleanup-pending"])
		XCTAssertEqual(repaired.map(\.rawValue), ["service-repaired-observed", "service-repair-pending"])
		XCTAssertEqual(Operation.Mode.install.helperResults, Set(installed.map(\.rawValue)))
		XCTAssertEqual(Operation.Mode.repair.helperResults, Set(repaired.map(\.rawValue)))
		XCTAssertEqual([Install.refused.rawValue, Repair.refused.rawValue], ["refused", "refused"])
		XCTAssertEqual([Install.cleanupPending.rawValue, Repair.cleanupPending.rawValue], ["cleanup-pending", "cleanup-pending"])
	}

	/// Between the last check of the copied helper and its run there is the cleaning of an old runtime, for an install alone.
	func testNothingStandsBetweenTheChecksAndTheHelper() throws {
		for (flag, between) in [(Operation.flag, "stale-step; "), (Operation.repairFlag, "")] {
			asked = []
			_ = try run(flag)
			let script = try XCTUnwrap(asked.first)
			XCTAssertTrue(script.contains(" ] || exit 77\n" + between + "task_step=helper; "), script)
			let stage = try XCTUnwrap(script.range(of: "/.runtime-installer-[0-9A-F-]{36}/Helper.app/Contents/MacOS/", options: .regularExpression))
			XCTAssertFalse(stage.isEmpty)
		}
	}

	func testAHashTheSystemDidNotVouchForIsNotDemanded() {
		XCTAssertEqual(Operation.sliceCodeHashes(helper, system: system), [Data(repeating: 9, count: 20)])
		let own = system.surroundings.system.information
		system.surroundings.system.information = { (errSecCSUnsigned, own($0).1) }
		XCTAssertNil(Operation.sliceCodeHashes(helper, system: system))
	}

	func testAStepEndsAtItsFirstOtherSign() {
		let marker = OwnedVirtualHIDDaemonReportMainOperation.failedStepMarker
		for sign in ["A", "Z", "@", "?", "`", "{", "0", "é"] { XCTAssertEqual(Operation.failedStep(marker + "copy" + sign + "x"), "copy", sign) }
	}

	/// The log tells a launcher that changed during the checks from one that was never in order.
	func testALauncherThatChangesDuringTheChecksIsSaidToHaveChangedThen() throws {
		let own = system.code, launcher = launcher!
		system.code = { try? launcher.writeProgram(); return own($0, $1) }
		XCTAssertEqual(try run(Operation.flag), 77)
		XCTAssertEqual(asked, [])
		XCTAssertEqual(logged.count, 1)
		XCTAssertTrue(logged[0].hasSuffix(", before the administrator prompt."), logged[0])
	}

	/// A crash report of the helper names the transaction it was in.
	func testEachTransactionRunsOnAQueueNamedAfterIt() throws {
		for (repairs, name) in [(false, ".idle-service-install"), (true, ".service-repair")] {
			let fixture = try OwnedRuntimeHelperFixture()
			defer { XCTAssertNoThrow(try fixture.remove()) }
			if repairs { try fixture.writeInstalled() }
			var names = Set<String>()
			fixture.instead = { _ in names.insert(String(cString: queueLabel(nil))); return nil }
			if repairs { _ = OwnedRuntimeServiceRepairEntry.run(fixture.site) }
			else { _ = OwnedRuntimeIdleServiceEntry.runFirstInstallation(fixture.site, place: fixture.place()) }
			XCTAssertEqual(names, [Identifiers.ServiceLabels.macosCore + name])
		}
	}
}
#endif
