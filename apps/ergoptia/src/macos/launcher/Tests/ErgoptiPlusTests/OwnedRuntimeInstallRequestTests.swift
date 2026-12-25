// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallRequestTests.swift

// ==============================================================================
// MODULE: Owned Runtime Install Request Tests
// DESCRIPTION:
// What stands between the user's click and the administrator prompt: this
// launcher, the downloaded helper and the keyboard driver are checked, each
// refusal has its own word, and nothing is asked before everything is in order.
// ==============================================================================

import CryptoKit
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstallRequestTests: XCTestCase {
	private typealias Operation = OwnedRuntimeInstallMainOperation
	private var launcher: OwnedRuntimePublisherFixture!
	private var system = OwnedRuntimeInstallMainOperation.System()
	private var helper: URL { launcher.parent.appendingPathComponent("Downloaded.app") }
	private var program: URL { helper.appendingPathComponent("Contents/MacOS/\(Identifiers.App.name)-Runtime-Installer") }
	/// The signing information of the whole helper and of each of its slices, and who signed it.
	private var fields: [String: Any] = [:], slices: [String: Data?] = [:], signer = Data()
	private var asked: [String] = [], answered: [String] = [], logged: [String] = []
	private var answer: (output: String, error: NSDictionary?) = ("", nil)
	private let installed = "OWNED_RUNTIME_INSTALL|1|files-published-services-observed-staging-retired"
	private let repaired = "OWNED_RUNTIME_REPAIR|1|service-repaired-observed"

	override func setUpWithError() throws { try begin() }
	override func tearDownWithError() throws { try launcher.remove(); launcher = nil; system = .init() }
	private func renew() throws { try launcher.remove(); try begin() }

	private func code(_ path: String) throws -> SecStaticCode {
		var code: SecStaticCode?
		XCTAssertEqual(SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code), errSecSuccess)
		return try XCTUnwrap(code)
	}
	private func begin() throws {
		launcher = try OwnedRuntimePublisherFixture()
		try FileManager.default.createDirectory(at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
		try OwnedRuntimeImageFixture().data().write(to: program)
		fields = OwnedRuntimePublisherFixture.fields(Identifiers.SigningIds.runtimeInstaller, program: program)
		fields[kSecCodeInfoCdHashes as String] = [Data(repeating: 7, count: 32)]
		slices = ["arm64": Data(repeating: 0xaa, count: 20), "x86_64": Data(repeating: 0xbb, count: 20)]
		signer = launcher.leaf; asked = []; answered = []; logged = []; answer = (installed + "\n", nil)
		let whole = try code("/bin/sh"), parts = ["arm64": try code("/bin/ls"), "x86_64": try code("/bin/cat")], helper = helper
		var here = launcher.surroundings()
		let own = here.system
		here.system.information = { [unowned self] asked in
			if asked === whole { return (errSecSuccess, fields) }
			guard let name = parts.first(where: { $0.value === asked })?.key else { return own.information(asked) }
			return (errSecSuccess, (slices[name] ?? nil).map { [kSecCodeInfoUnique as String: $0] } ?? [:])
		}
		here.system.certificate = { [unowned self] in
			$0[kSecCodeInfoIdentifier as String] as? String == Identifiers.SigningIds.runtimeInstaller ? signer : own.certificate($0)
		}
		system = .init()
		system.surroundings = here
		system.helper = { .success(helper) }
		system.driverPackage = { .init(path: "/kept/driver.pkg", sha256: String(repeating: "c", count: 64), team: "ABCDE12345") }
		system.daemonInstalled = { true }
		system.staleRuntimeProgram = { "stale-step; " }
		system.code = { [unowned self] place, architecture in
			XCTAssertEqual(place, helper)
			guard let architecture else { return whole }
			return slices[architecture] == nil ? nil : parts[architecture]
		}
		system.prompt = { [unowned self] script in { self.asked.append(script); return self.answer } }
		system.write = { [unowned self] in answered.append(String(decoding: $0, as: UTF8.self)) }
		system.log = { [unowned self] in logged.append($0) }
	}
	private func run(_ flag: String = Operation.flag) throws -> Int32 {
		let system = system
		return try offMainThread { Operation.run(arguments: ["launcher", flag], system: system) }
	}
	private func assertRefused(_ reason: String, _ flag: String = Operation.flag, _ name: String = "", line: UInt = #line) throws {
		XCTAssertEqual(try run(flag), 77, "\(reason) \(name)", line: line)
		let kind = flag == Operation.flag ? "INSTALL" : "REPAIR"
		XCTAssertEqual(answered, ["OWNED_RUNTIME_\(kind)_REQUEST|1|refused|\(reason)\n"], name, line: line)
		XCTAssertEqual(asked, [], "\(reason) \(name): nothing is asked", line: line)
		XCTAssertEqual(logged.count, 1, line: line)
		let log = try XCTUnwrap(logged.first).components(separatedBy: "refused (\(reason)): ")
		XCTAssertEqual(log.count, 2, "\(logged)", line: line)
		XCTAssertEqual(log.first, flag == Operation.flag ? "owned runtime install: " : "owned runtime service repair: ", line: line)
		XCTAssertGreaterThan(log.last?.split(separator: " ").count ?? 0, 4, "\(logged): a sentence says why", line: line)
		try renew()
	}

	func testAWholeRequestAsksOnceAndRelaysTheAnswer() throws {
		XCTAssertEqual(try run(), 0)
		XCTAssertEqual(answered, [installed + "\n"])
		XCTAssertEqual(asked.count, 1)
		let script = try XCTUnwrap(asked.first)
		XCTAssertTrue(script.hasPrefix("do shell script \"/usr/bin/env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin /bin/sh -c "))
		XCTAssertTrue(script.hasSuffix(" with administrator privileges"))
		let digest = SHA256.hash(data: try Data(contentsOf: program)).map { String(format: "%02x", $0) }.joined()
		for part in [helper.path, digest, String(repeating: "aa", count: 20), String(repeating: "bb", count: 20), "stale-step; ", "--owned-install-first",
					 "/.runtime-installer-"] {
			XCTAssertTrue(script.contains(part), part)
		}
		XCTAssertFalse(script.contains("driver.pkg"), "the daemon is there")
		XCTAssertEqual(logged, ["owned runtime install: asking for the administrator prompt.", "owned runtime install: the helper answered \(installed)."])
	}

	func testARepairTouchesNeitherTheDriverNorTheOldRuntime() throws {
		answer = (repaired, nil)
		XCTAssertEqual(try run(Operation.repairFlag), 0)
		XCTAssertEqual(answered, [repaired + "\n"])
		let script = try XCTUnwrap(asked.first)
		XCTAssertTrue(script.contains(OwnedRuntimeServiceRepairEntry.argument))
		XCTAssertFalse(script.contains("stale-step") || script.contains("driver.pkg"))
		try renew()
		system.daemonInstalled = { false }
		try assertRefused("driver_absent", Operation.repairFlag)
	}

	func testAMacWithoutTheDriverInstallsTheKeptPackageFirst() throws {
		system.daemonInstalled = { false }
		XCTAssertEqual(try run(), 0)
		let script = try XCTUnwrap(asked.first)
		let driver = try XCTUnwrap(script.range(of: "/kept/driver.pkg")), stale = try XCTUnwrap(script.range(of: "stale-step"))
		XCTAssertLessThan(driver.lowerBound, stale.lowerBound)
		try renew()
		system.daemonInstalled = { false }; system.driverPackage = { nil }
		try assertRefused("driver_package_absent")
	}

	func testEachRefusalHasItsOwnWord() throws {
		let changes: [(String, () throws -> Void)] = [
			("launcher_unsigned", { self.launcher.fields[kSecCodeInfoCMS as String] = Data() }),
			("launcher_identifier_mismatch", { self.system.surroundings.identifier = { "other" } }),
			("artifact_download_absent", { self.system.helper = { .failure(.downloadAbsent) } }),
			("artifact_receipt_mismatch", { self.system.helper = { .failure(.receiptMismatch) } }),
			("helper_unreadable", { try FileManager.default.removeItem(at: self.helper) }),
			("helper_unreadable", { try FileManager.default.removeItem(at: self.program) }),
			("helper_signature_invalid", { self.system.code = { _, _ in nil } }),
			("helper_signature_invalid", { self.fields[kSecCodeInfoIdentifier as String] = Identifiers.BundleIds.launcher }),
			("helper_signature", { self.signer = Data("another".utf8) }),
			("helper_code_hashes", { self.fields[kSecCodeInfoCdHashes as String] = [Data]() }),
			("helper_code_hashes", { self.slices = [:] }), ("helper_code_hashes", { self.slices["arm64"] = .some(nil) }),
			("helper_code_hashes", { self.slices["arm64"] = Data(repeating: 1, count: 32) }),
			("helper_code_hashes", { self.slices["arm64"] = self.slices["x86_64"] }),
			("helper_executable", { try Data("not a program".utf8).write(to: self.program) }),
			("administrator_prompt_unavailable", { self.system.prompt = { _ in nil } }),
		]
		for (index, (reason, change)) in changes.enumerated() {
			try change()
			try assertRefused(reason, Operation.flag, "\(index)")
		}
	}

	func testAHelperOfOneArchitectureIsAdmittedByItsOwnHash() throws {
		slices = ["arm64": Data(repeating: 0xaa, count: 20)]
		XCTAssertEqual(try run(), 0)
		XCTAssertFalse(try XCTUnwrap(asked.first).contains(" or cdhash"))
	}

	func testWhatChangesWhileItIsCheckedIsRefused() throws {
		let program = program, bundled = launcher.program
		let own = system.code
		system.code = { _ = try? Data("changed".utf8).write(to: program.deletingLastPathComponent().appendingPathComponent("more")); return own($0, $1) }
		try assertRefused("helper_unreadable")
		let again = system.code
		system.code = { [launcher = launcher!] in try? launcher.writeProgram(); return again($0, $1) }
		try assertRefused("launcher_image_changed")
		XCTAssertNotEqual(bundled, self.launcher.program)
	}

	func testAStepOrATrailIsReadUpToItsLimit() {
		let marker = OwnedVirtualHIDDaemonReportMainOperation.failedStepMarker, trail = Operation.trailMarker
		XCTAssertEqual(Operation.failedStep("first " + marker + "copy then " + marker + "a_z step"), "a_z")
		XCTAssertEqual(Operation.failedStep(marker + String(repeating: "a", count: 32)), String(repeating: "a", count: 32))
		XCTAssertNil(Operation.failedStep(marker + String(repeating: "a", count: 33)))
		XCTAssertNil(Operation.failedStep(marker + "9"))
		let whole = String(repeating: "n", count: Operation.trailLimit)
		XCTAssertEqual(Operation.trailCause(trail + whole), whole)
		XCTAssertEqual(Operation.trailCause(trail + whole + "x"), whole)
		XCTAssertEqual(Operation.trailCause(trail + "one two" + trail + "one" + trail + "three"), "one,three")
		let line = String(repeating: "e", count: 8000)
		XCTAssertEqual(Operation.oneLine(line), line)
		XCTAssertEqual(Operation.oneLine(line + "f"), line + "…")
		XCTAssertEqual(Operation.oneLine(" one \n\n two\r\n"), "one | two")
	}
	func testARequestHoldsNoFileOnceItIsAnswered() throws {
		let files = steadyOpenFileCount()
		XCTAssertEqual(try run(), 0)
		assertOpenFiles(comeBackTo: files, "the launcher and the helper are let go")
	}

	func testOnlyAUserAwayFromTheMainThreadMayAsk() throws {
		XCTAssertEqual(Operation.run(arguments: ["launcher", Operation.flag], system: system), 64)
		XCTAssertEqual(try run("--other"), 64)
		for users in [(0, 0), (501, 0), (0, 501), (501, 502)] as [(uid_t, uid_t)] {
			system.surroundings.users = { users }
			XCTAssertEqual(try run(), 64, "\(users)")
		}
		XCTAssertEqual(answered, []); XCTAssertEqual(asked, []); XCTAssertEqual(logged, [])
	}

	func testAClosedPromptAndAnAnswerNobodyReadsAreSaid() throws {
		answer = ("", [NSAppleScript.errorNumber: -128])
		XCTAssertEqual(try run(), 1)
		XCTAssertEqual(answered, ["OWNED_RUNTIME_INSTALL_REQUEST|1|cancelled\n"])
		XCTAssertEqual(logged.last, "owned runtime install: the administrator prompt was cancelled.")
		system.write = { _ in throw POSIXError(.EPIPE) }
		XCTAssertEqual(try run(), 75)
	}
}
