// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallAnswerTests.swift

// ==============================================================================
// MODULE: Owned Runtime Install Answer Tests
// DESCRIPTION:
// What the administrator shell does around the install helper, run for real in
// a test folder, and the one line the menu reads afterwards: success, half
// finished, refused or closed by the user.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstallAnswerTests: XCTestCase {
	private typealias Main = OwnedRuntimeInstallMainOperation
	private var folder: URL!

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("an install's " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	// =========================================
	// ===== 1.1) The administrator shell ======
	// =========================================

	private func runs(_ script: String, mode: Main.Mode = .install, stage: String? = nil, replacing: String = "/bin/launchctl", with other: String = "/usr/bin/true") throws -> (status: Int32, output: String, errors: String) {
		let program = folder.appendingPathComponent("helper's program")
		try ("#!/bin/sh\n" + script + "\n").write(to: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program.path, 0o755), 0)
		let shell = Process(), output = Pipe(), errors = Pipe()
		shell.executableURL = URL(fileURLWithPath: "/bin/sh")
		shell.arguments = ["-c", "set -eu; " + Main.helperTransaction(program.path, mode: mode, stage: stage ?? folder.appendingPathComponent("stage").path)
			.replacingOccurrences(of: replacing, with: other)]
		shell.environment = ["ERGOPTI_TEST_INHERITED": "yes"]
		shell.standardOutput = output
		shell.standardError = errors
		try shell.run()
		let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
		let refusal = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
		shell.waitUntilExit()
		return (shell.terminationStatus, text, refusal)
	}

	func testTheHelperGetsOneArgumentAndNoneOfTheUsersVariables() throws {
		let script = "echo \"$#|$1|$PATH|${ERGOPTI_TEST_INHERITED:-none}\""
		let path = "/usr/bin:/bin:/usr/sbin:/sbin"
		XCTAssertEqual(try runs(script).output, "1|--owned-install-first|\(path)|none\n")
		XCTAssertEqual(try runs(script, mode: .repair).output, "1|\(OwnedRuntimeServiceRepairEntry.argument)|\(path)|none\n")
	}

	func testOnlyARepairThatSucceededStartsAStoppedCore() throws {
		let start = "/bin/launchctl kickstart system/\(Identifiers.ServiceLabels.macosCore)"
		let mark = folder.appendingPathComponent("started").path
		for (mode, status, expected) in [(Main.Mode.repair, 0, true), (.repair, 77, false), (.install, 0, false)] {
			_ = try runs("exit \(status)", mode: mode, replacing: start, with: "/usr/bin/touch " + OwnedVirtualHIDDaemonReportMainOperation.quote(mark))
			XCTAssertEqual(FileManager.default.fileExists(atPath: mark), expected, "\(mode) \(status)")
			try? FileManager.default.removeItem(atPath: mark)
		}
	}

	func testAFinishedHelperSaysEverythingOnOneOutput() throws {
		let result = try runs("echo answer; echo trail >&2")
		XCTAssertEqual(result.status, 0)
		XCTAssertEqual(result.output, "answer\ntrail\n")
		XCTAssertEqual(result.errors, "")
	}

	func testAFailedHelperKeepsItsStatusAndItsTrail() throws {
		let result = try runs("echo answer; echo trail >&2; exit 77")
		XCTAssertEqual(result.status, 77)
		XCTAssertEqual(result.output, "")
		XCTAssertEqual(result.errors, "answer\ntrail\n")
	}

	func testOnlyTheStagedCopyIsRemovedWhateverTheHelperSays() throws {
		let manager = FileManager.default
		let stage = folder.appendingPathComponent("stage"), kept = folder.appendingPathComponent("kept")
		try manager.createDirectory(at: kept.appendingPathComponent("inside"), withIntermediateDirectories: true)
		for status in [0, 77] {
			try manager.createDirectory(at: stage.appendingPathComponent("Helper.app"), withIntermediateDirectories: true)
			XCTAssertEqual(try runs("exit \(status)").status, Int32(status))
			XCTAssertFalse(manager.fileExists(atPath: stage.path), "\(status)")
		}
		// Someone put a link in its place: neither the link nor its target is touched.
		XCTAssertEqual(symlink(kept.path, stage.path), 0)
		XCTAssertEqual(try runs("exit 0").status, 0)
		XCTAssertEqual(try manager.destinationOfSymbolicLink(atPath: stage.path), kept.path)
		XCTAssertTrue(manager.fileExists(atPath: kept.appendingPathComponent("inside").path))
	}

	// ============================================
	// ===== 1.2) The line the menu reads =========
	// ============================================

	private func failure(_ number: Int?, _ message: String?) -> NSDictionary {
		var fields: [String: Any] = [:]
		if let number { fields[NSAppleScript.errorNumber] = number }
		if let message { fields[NSAppleScript.errorMessage] = message }
		return fields as NSDictionary
	}
	private func assertOutcome(_ error: NSDictionary?, output: String = "", mode: Main.Mode = .install, _ line: String, _ status: Int32,
							   _ log: String, at position: UInt = #line) {
		let outcome = Main.outcome(error: error, output: output, mode: mode)
		XCTAssertEqual(outcome.line, line, line: position)
		XCTAssertEqual(outcome.status, status, line: position)
		XCTAssertEqual(outcome.log, log, line: position)
	}

	func testAClosedPromptIsNotAFailure() {
		assertOutcome(failure(-128, "User canceled."), "OWNED_RUNTIME_INSTALL_REQUEST|1|cancelled", 1, "the administrator prompt was cancelled")
		assertOutcome(failure(-128, nil), mode: .repair, "OWNED_RUNTIME_REPAIR_REQUEST|1|cancelled", 1, "the administrator prompt was cancelled")
	}

	func testAFailedShellNamesItsStepAndTheHelpersTrail() {
		let marker = OwnedVirtualHIDDaemonReportMainOperation.failedStepMarker, trail = Main.trailMarker
		assertOutcome(failure(77, "\(trail)refused-destination\n\(marker)helper\n"), "OWNED_RUNTIME_INSTALL_REQUEST|1|failed|77|helper|refused-destination", 75,
			"the administrator shell failed with status 77 at step helper: \(trail)refused-destination | \(marker)helper")
		assertOutcome(failure(1, "\(marker)codesign"), mode: .repair, "OWNED_RUNTIME_REPAIR_REQUEST|1|failed|1|codesign", 75,
			"the administrator shell failed with status 1 at step codesign: \(marker)codesign")
		// Without a step, the trail alone could be read as one: it stays in the log.
		assertOutcome(failure(2, "\(trail)x"), "OWNED_RUNTIME_INSTALL_REQUEST|1|failed|2", 75,
			"the administrator shell failed with status 2 at step unnamed: \(trail)x")
		assertOutcome(failure(nil, nil), "OWNED_RUNTIME_INSTALL_REQUEST|1|failed|0", 75, "the administrator shell failed with status 0 at step unnamed: ")
	}

	func testASuccessfulShellRelaysTheHelpersOwnLine() {
		let whole = "OWNED_RUNTIME_INSTALL|1|files-published-services-observed-staging-retired"
		let half = "OWNED_RUNTIME_INSTALL|1|files-published-service-cleanup-pending"
		assertOutcome(nil, output: whole + "\n", whole, 0, "the helper answered \(whole)")
		assertOutcome(nil, output: "\(Main.trailMarker)core-print-5\n\(half)", half + "|core-print-5", 0, "the helper answered \(half)|core-print-5")
		for output in ["", "done", whole + "\n" + half, "OWNED_RUNTIME_INSTALL|1|refused"] {
			assertOutcome(nil, output: output, "OWNED_RUNTIME_INSTALL_REQUEST|1|failed|unanswered", 75, "the helper answered no closed result line")
		}
		assertOutcome(nil, output: whole, mode: .repair, "OWNED_RUNTIME_REPAIR_REQUEST|1|failed|unanswered", 75, "the helper answered no closed result line")
	}
}
