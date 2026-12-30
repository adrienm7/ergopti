// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/FormerIdentityTrailTests.swift

// ==============================================================================
// MODULE: Former Identity Trail Tests
// DESCRIPTION:
// What the move from the former name leaves in the launcher's log, so that a
// report from a user says what happened. Every system call but the rename of a
// folder of the test is played.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class FormerIdentityTrailTests: XCTestCase {
	private typealias Migration = FormerIdentityMigration
	private typealias Former = Identifiers.MacosFormer
	private var system = FormerIdentityMigration.System()
	private var stored: [String: [String: String]] = [:], synchronized: [String] = [], opened: [String] = []
	private var folder: URL!
	private var mark: UInt64 = 0

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("trail-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		system.preferences.keys = { [unowned self] in stored[$0].map { Array($0.keys) } ?? [] }
		system.preferences.value = { [unowned self] in (stored[$1]?[$0]).map { $0 as NSString } }
		system.preferences.set = { [unowned self] key, value, domain in stored[domain, default: [:]][key] = "\(value)" }
		system.preferences.synchronize = { [unowned self] in synchronized.append($0) }
		system.run = { _, _ in 3 }
		system.trash = { _ in nil }
		system.open = { [unowned self] in opened.append($0) }
		LauncherLog.write("test: former identity trail")
		mark = logSize()
	}
	override func tearDownWithError() throws { system = .init(); try FileManager.default.removeItem(at: folder) }

	private func logSize() -> UInt64 {
		((try? FileManager.default.attributesOfItem(atPath: LauncherLog.filePath))?[.size] as? NSNumber)?.uint64Value ?? 0
	}
	private func assertTrail(_ words: String..., line: UInt = #line) {
		guard let file = FileHandle(forReadingAtPath: LauncherLog.filePath) else { return XCTFail("no log", line: line) }
		defer { file.closeFile() }
		file.seek(toFileOffset: logSize() >= mark ? mark : 0)
		let written = String(decoding: file.readDataToEndOfFile(), as: UTF8.self)
		for word in words { XCTAssertTrue(written.contains(word), "\(word)\n\(written)", line: line) }
	}

	func testNothingToCopyWritesNothing() {
		XCTAssertEqual(Migration.copyPreferences(from: "former", to: "new", in: system.preferences), 0)
		XCTAssertEqual(synchronized, [])
		stored["former"] = ["a": "one"]
		XCTAssertEqual(Migration.copyPreferences(from: "former", to: "new", in: system.preferences), 1)
		XCTAssertEqual(synchronized, ["new"])
	}

	func testTheCopyAndTheFormerAgentAreWrittenDown() {
		stored = [Former.launcherBundleId: ["a": "one", "b": "two"]]
		Migration.migratePreferencesOnce(in: system)
		assertTrail("former identity migration started", "former remap guardian gui/\(getuid())/\(Former.remapGuardianLabel): bootout status 3",
			"former identity migration succeeded: 2 launcher and 0 runtime preferences copied")
		system.run = { _, _ in throw POSIXError(.ENOENT) }
		Migration.retireInterimGuardianOnce(in: system)
		assertTrail("/\(Former.interimRemapGuardianLabel) could not be booted out: ")
	}

	@MainActor func testEachChangeOfBundleIsWrittenDown() throws {
		let former = folder.path + "/Former.app", new = folder.path + "/New.app"
		try FileManager.default.createDirectory(atPath: former, withIntermediateDirectories: false)
		XCTAssertTrue(Migration.start(.rename(from: former, to: new), from: former, in: system))
		assertTrail("former bundle rename started: \(former) -> \(new)", "former bundle rename succeeded: starting \(new)")
		XCTAssertTrue(Migration.start(.startNewer(retire: former, start: new), from: former, in: system))
		assertTrail("a newer copy holds \(new); retiring \(former)")
		XCTAssertFalse(Migration.start(.replaceOlder(from: former, to: new), from: former, in: system))
		assertTrail("an older copy holds \(new); moving it to the Trash", "former bundle rename failed: ",
			"the app keeps running from \(former)")
	}
}
