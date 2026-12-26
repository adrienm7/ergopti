// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/FormerIdentityStartTests.swift

// ==============================================================================
// MODULE: Former Identity Start Tests
// DESCRIPTION:
// The first start of an install made under the former name: its preferences are
// copied once and its agents retired once, and its bundle takes the new name or
// says why it could not.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class FormerIdentityStartTests: XCTestCase {
	private typealias Migration = FormerIdentityMigration
	private typealias Former = Identifiers.MacosFormer
	private var system = Migration.System()
	private var stored: [String: [String: String]] = [:], kept: [String: [String: String]] = [:]
	private var ran: [[String]] = [], opened: [String] = [], trashed: [String] = [], folder: URL!

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("former-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		system.preferences.keys = { [unowned self] in stored[$0].map { Array($0.keys) } ?? [] }
		system.preferences.value = { [unowned self] in (stored[$1]?[$0]).map { $0 as NSString } }
		system.preferences.set = { [unowned self] key, value, domain in stored[domain, default: [:]][key] = "\(value)" }
		system.preferences.synchronize = { [unowned self] in kept[$0] = stored[$0] }
		system.run = { [unowned self] in ran.append([$0] + $1); return 0 }
		system.trash = { [unowned self] in trashed.append($0); return nil }
		system.open = { [unowned self] in opened.append($0) }
	}
	override func tearDownWithError() throws { system = .init(); try FileManager.default.removeItem(at: folder) }
	private func bootout(_ label: String) -> [String] { ["/bin/launchctl", "bootout", "gui/\(getuid())/\(label)"] }

	func testTheFormerPreferencesAreCopiedOnce() {
		stored = [Former.launcherBundleId: ["a": "one", "b": "two"], Former.hammerspoonBundleId: ["c": "three", kHammerspoonConfigKey: "old"], kErgoptiBundleId: ["b": "nine"]]
		Migration.migratePreferencesOnce(in: system)
		XCTAssertEqual(kept[kErgoptiBundleId], ["a": "one", "b": "nine", Migration.migratedKey: "1"], "a choice already made stays")
		XCTAssertEqual(kept[kEmbeddedHammerspoonBundleId], ["c": "three", Migration.noticeSettingKey: "1"], "the launcher writes the place of its files itself")
		XCTAssertEqual(ran, [bootout(Former.remapGuardianLabel)])
		stored[Former.launcherBundleId]?["d"] = "four"
		Migration.migratePreferencesOnce(in: system)
		XCTAssertNil(stored[kErgoptiBundleId]?["d"], "once")
		XCTAssertEqual(ran.count, 1)
		XCTAssertEqual(Migration.migratedKey, "ergopti_former_identity_migrated")
	}

	func testEitherFormerProgramIsEnough() {
		for domain in [Former.launcherBundleId, Former.hammerspoonBundleId] {
			stored = [domain: ["a": "one"]]; ran = []
			Migration.migratePreferencesOnce(in: system)
			XCTAssertEqual(ran.count, 1, domain)
			XCTAssertEqual(stored[kEmbeddedHammerspoonBundleId]?[Migration.noticeSettingKey], "1", domain)
		}
	}

	func testANewInstallHasNothingToCopyAndSaysNothing() {
		Migration.migratePreferencesOnce(in: system)
		XCTAssertEqual(kept, [kErgoptiBundleId: [Migration.migratedKey: "1"]])
		XCTAssertEqual(ran, [])
	}

	func testTheInterimAgentIsRetiredOnceEvenWhenItIsNotThere() {
		struct Absent: Error {}
		system.run = { [unowned self] in ran.append([$0] + $1); throw Absent() }
		Migration.retireInterimGuardianOnce(in: system)
		Migration.retireInterimGuardianOnce(in: system)
		XCTAssertEqual(ran, [bootout(Former.interimRemapGuardianLabel)])
		XCTAssertEqual(kept, [kErgoptiBundleId: ["ergopti_interim_guardian_retired": "1"]])
	}

	func testAProgramIsRunInSilenceAndItsStatusRead() throws {
		let own = Migration.System()
		let mark = folder.path + "/ran"
		XCTAssertEqual(try own.run("/bin/sh", ["-c", "echo said; echo wrong >&2; echo \"$0\" > '\(mark)'; exit 5", "word"]), 5)
		XCTAssertEqual(try String(contentsOfFile: mark, encoding: .utf8), "word\n")
		XCTAssertThrowsError(try own.run("/nowhere/program", []))
	}

	// ==============================
	// ===== The bundle's name =====
	// ==============================

	private func bundle(_ name: String) throws -> String {
		let path = folder.appendingPathComponent(name).path
		try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: false)
		return path
	}
	private var failure: String? { kept[kEmbeddedHammerspoonBundleId]?[Migration.renameFailureSettingKey] }

	@MainActor func testTheBundleTakesItsNewNameAndOpens() throws {
		let former = try bundle("Former.app"), new = folder.path + "/New.app"
		XCTAssertTrue(Migration.start(.rename(from: former, to: new), from: former, in: system))
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["New.app"])
		XCTAssertEqual(opened, [new]); XCTAssertEqual(trashed, []); XCTAssertNil(failure)
	}

	@MainActor func testAnOlderCopyLeavesItsPlace() throws {
		let former = try bundle("Former.app"), new = try bundle("New.app"), away = folder.path + "/away"
		system.trash = { [unowned self] in trashed.append($0); XCTAssertEqual(rename($0, away), 0); return nil }
		XCTAssertTrue(Migration.start(.replaceOlder(from: former, to: new), from: former, in: system))
		XCTAssertEqual(trashed, [new]); XCTAssertEqual(opened, [new])
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(), ["New.app", "away"])
	}

	@MainActor func testANewerCopyOpensInstead() throws {
		XCTAssertTrue(Migration.start(.startNewer(retire: "/a/Former.app", start: "/a/New.app"), from: "/a/Former.app", in: system))
		XCTAssertEqual(trashed, ["/a/Former.app"]); XCTAssertEqual(opened, ["/a/New.app"])
	}

	@MainActor func testAMoveThatFailsKeepsTheNameAndSaysWhy() throws {
		let former = try bundle("Former.app"), new = try bundle("New.app")
		XCTAssertFalse(Migration.start(.keep, from: former, in: system))
		XCTAssertNil(failure)
		XCTAssertFalse(Migration.start(.blocked("a reason"), from: former, in: system))
		XCTAssertEqual(failure, "a reason")
		XCTAssertFalse(Migration.start(.rename(from: former, to: new), from: former, in: system))
		XCTAssertEqual(failure, "the rename to \(new) failed: File exists")
		system.trash = { _ in "no room" }
		XCTAssertFalse(Migration.start(.replaceOlder(from: former, to: new), from: former, in: system))
		XCTAssertEqual(failure, "the older copy \(new) could not be moved to the Trash: no room")
		XCTAssertFalse(Migration.start(.startNewer(retire: former, start: new), from: former, in: system))
		XCTAssertEqual(failure, "\(former) could not be moved to the Trash: no room")
		XCTAssertEqual(opened, [])
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(), ["Former.app", "New.app"])
	}
}
