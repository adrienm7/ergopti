// Tests/ErgoptiPlusTests/CopyHandoverTests.swift

// ==============================================================================
// MODULE: Copy Handover Tests
// DESCRIPTION:
// Runs the real handover shell beside a real process, with a script in place of
// the system's opener: the copy is opened only once the process has ended, a
// refusal is tried again, and a last refusal reaches the log.
// ==============================================================================

import XCTest
@testable import ErgoptiPlus

final class CopyHandoverTests: XCTestCase {
	private var folder: URL!
	private var log: String { folder.appendingPathComponent("launcher.log").path }
	private var opened: String { folder.appendingPathComponent("opened").path }
	/// A bundle path a shell would split or expand if it were not quoted.
	private let bundle = "/Applications/It's a $HOME copy.app"

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("copy handover " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
	}

	override func tearDownWithError() throws {
		try FileManager.default.removeItem(at: folder)
	}

	/// Writes an opener that records its argument, refusing the first `refusals` times.
	private func opener(refusals: Int) throws -> String {
		let path = folder.appendingPathComponent("opener").path
		let script = """
			#!/bin/sh
			printf '%s\\n' "$1" >> '\(opened)'
			if [ "$(/usr/bin/wc -l < '\(opened)')" -le \(refusals) ]; then echo refused >&2; exit 1; fi
			"""
		try script.write(toFile: path, atomically: true, encoding: .utf8)
		try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path)
		return path
	}

	private func process(_ seconds: String) throws -> Process {
		let process = Process()
		process.executableURL = URL(fileURLWithPath: "/bin/sleep")
		process.arguments = [seconds]
		try process.run()
		return process
	}

	private func openings() -> [String] {
		((try? String(contentsOfFile: opened, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
	}

	func testTheCopyIsOpenedOnlyOnceTheProcessHasEnded() throws {
		let running = try process("60")
		let shell = try CopyHandover.arm(path: bundle, after: running.processIdentifier, opener: opener(refusals: 0), log: log)
		Thread.sleep(forTimeInterval: 1)
		XCTAssertTrue(shell.isRunning)
		XCTAssertEqual(openings(), [], "nothing opens while the process runs")
		running.terminate()
		running.waitUntilExit()
		shell.waitUntilExit()
		XCTAssertEqual(shell.terminationStatus, 0)
		XCTAssertEqual(openings(), [bundle])
		XCTAssertFalse(FileManager.default.fileExists(atPath: log))
	}

	func testARefusedOpeningIsTriedAgain() throws {
		let ended = try process("0")
		ended.waitUntilExit()
		let shell = try CopyHandover.arm(path: bundle, after: ended.processIdentifier, opener: opener(refusals: 2), log: log)
		shell.waitUntilExit()
		XCTAssertEqual(shell.terminationStatus, 0)
		XCTAssertEqual(openings(), [bundle, bundle, bundle])
	}

	func testALastRefusalIsWrittenToTheLog() throws {
		let ended = try process("0")
		ended.waitUntilExit()
		let shell = try CopyHandover.arm(path: bundle, after: ended.processIdentifier, opener: opener(refusals: 99), log: log)
		shell.waitUntilExit()
		XCTAssertEqual(shell.terminationStatus, 1)
		XCTAssertEqual(try String(contentsOfFile: log, encoding: .utf8),
			"ERROR: the copy at \(bundle) could not be opened: refused\n")
	}
}
