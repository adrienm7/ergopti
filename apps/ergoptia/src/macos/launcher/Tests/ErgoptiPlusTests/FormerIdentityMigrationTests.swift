// Tests/ErgoptiPlusTests/FormerIdentityMigrationTests.swift

// ==============================================================================
// MODULE: Former Identity Migration Tests
// DESCRIPTION:
// Replays the 1.1.x/1.2.0 to new-name path: Sparkle leaves the new build at the
// former bundle name, the first start renames it without ever replacing a
// foreign bundle (an older copy of the app goes to the Trash, a newer one runs
// instead), a refusal is left for the Lua notice, and the former preferences
// are copied once without overwriting a newer value.
// ==============================================================================

import Darwin
import XCTest
@testable import ErgoptiPlus

final class FormerIdentityMigrationTests: XCTestCase {
	private let former = "/Applications/" + Identifiers.MacosFormer.bundle
	private let renamed = "/Applications/" + Identifiers.App.bundle

	func testTheFormerAndNewNamesDiffer() {
		XCTAssertNotEqual(Identifiers.MacosFormer.bundle, Identifiers.App.bundle)
		XCTAssertEqual(kErgoptiBundleId, Identifiers.BundleIds.launcher)
		XCTAssertNotEqual(Identifiers.MacosFormer.launcherBundleId, kErgoptiBundleId)
	}

	/// The installer helper derives the runtime's system folder from the bundle name; the launcher's generated folder
	/// table must name the same folder, or the helper and the launcher would look in two places.
	func testTheRuntimeSystemFolderIsTheApplicationName() {
		XCTAssertEqual(kOwnedRuntimeSystemFolderName, kMacOSOwnedRuntimeSystemFolderName)
		XCTAssertFalse(kMacOSFormerOwnedRuntimeSystemFolderNames.contains(kOwnedRuntimeSystemFolderName))
	}

	private func plan(_ path: String, _ identifier: String?, version: String? = "100",
		existing: @escaping (String) -> FormerIdentityMigration.BundleRecord? = { _ in nil })
		-> FormerIdentityMigration.BundlePlan {
		FormerIdentityMigration.bundlePlan(bundlePath: path, bundleIdentifier: identifier, bundleVersion: version,
			existing: existing)
	}

	func testASparkleUpdatedFormerBundleIsRenamedBesideItself() {
		XCTAssertEqual(plan(former, kErgoptiBundleId), .rename(from: former, to: renamed))
	}

	func testTheNewNameIsKept() {
		XCTAssertEqual(plan(renamed, kErgoptiBundleId), .keep)
	}

	func testAnotherIdentityUnderTheFormerNameIsNeverRenamed() {
		XCTAssertEqual(plan(former, Identifiers.MacosFormer.launcherBundleId), .keep, "a real 1.1.x bundle is not this build")
	}

	/// Field report 2026-12-18 (former-bundle-stale-copy): after a Sparkle update in place the app kept running as
	/// the former bundle name. An older copy of the app under the new name used to block the rename for good.
	func testAnOlderCopyUnderTheNewNameIsReplaced() {
		let older = FormerIdentityMigration.BundleRecord(identifier: kErgoptiBundleId, version: "99")
		XCTAssertEqual(plan(former, kErgoptiBundleId) { $0 == self.renamed ? older : nil },
			.replaceOlder(from: former, to: renamed))
		let formerBuild = FormerIdentityMigration.BundleRecord(
			identifier: Identifiers.MacosFormer.launcherBundleId, version: "100")
		XCTAssertEqual(plan(former, kErgoptiBundleId) { $0 == self.renamed ? formerBuild : nil },
			.replaceOlder(from: former, to: renamed), "an equal version keeps the copy that runs")
	}

	func testANewerCopyUnderTheNewNameRunsInstead() {
		let newer = FormerIdentityMigration.BundleRecord(identifier: kErgoptiBundleId, version: "100.1")
		XCTAssertEqual(plan(former, kErgoptiBundleId) { $0 == self.renamed ? newer : nil },
			.startNewer(retire: former, start: renamed))
	}

	func testAForeignAppUnderTheNewNameBlocksTheRename() {
		let foreign = FormerIdentityMigration.BundleRecord(identifier: "com.example.other", version: "1")
		guard case .blocked = plan(former, kErgoptiBundleId, existing: { $0 == self.renamed ? foreign : nil }) else {
			return XCTFail("a foreign app is never replaced")
		}
		let unreadable = FormerIdentityMigration.BundleRecord(identifier: nil, version: nil)
		guard case .blocked = plan(former, kErgoptiBundleId, existing: { $0 == self.renamed ? unreadable : nil }) else {
			return XCTFail("an unreadable entry is never replaced")
		}
	}

	func testATranslocatedCopyIsNotRenamed() {
		let path = "/private/var/folders/x/AppTranslocation/ABC/d/" + Identifiers.MacosFormer.bundle
		guard case .blocked = plan(path, kErgoptiBundleId) else { return XCTFail("expected a refusal") }
	}

	func testTheBundleRecordReadsTheTargetWithoutFollowingIt() throws {
		let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
		try FileManager.default.createDirectory(at: root.appendingPathComponent("A.app/Contents"),
			withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: root) }
		XCTAssertNil(FormerIdentityMigration.bundleRecord(at: root.appendingPathComponent("B.app").path))
		let info: NSDictionary = ["CFBundleIdentifier": kErgoptiBundleId, "CFBundleVersion": "7"]
		XCTAssertTrue(info.write(toFile: root.appendingPathComponent("A.app/Contents/Info.plist").path, atomically: true))
		XCTAssertEqual(FormerIdentityMigration.bundleRecord(at: root.appendingPathComponent("A.app").path),
			FormerIdentityMigration.BundleRecord(identifier: kErgoptiBundleId, version: "7"))
		try FileManager.default.createSymbolicLink(atPath: root.appendingPathComponent("L.app").path,
			withDestinationPath: "/nonexistent")
		XCTAssertNotNil(FormerIdentityMigration.bundleRecord(at: root.appendingPathComponent("L.app").path),
			"a dangling link still occupies the name")
	}

	func testARefusedRenameIsLeftForTheNotice() {
		let user = kCFPreferencesCurrentUser, host = kCFPreferencesAnyHost
		let domain = kEmbeddedHammerspoonBundleId as CFString, key = FormerIdentityMigration.renameFailureSettingKey as CFString
		let before = CFPreferencesCopyValue(key, domain, user, host)
		defer { CFPreferencesSetValue(key, before, domain, user, host); CFPreferencesSynchronize(domain, user, host) }
		FormerIdentityMigration.recordRenameFailure("Permission denied")
		XCTAssertEqual(CFPreferencesCopyValue(key, domain, user, host) as? String, "Permission denied")
		XCTAssertEqual(FormerIdentityMigration.renameFailureSettingKey,
			"ergopti." + Identifiers.MacosNotifications.formerBundleRenameFailureSetting)
	}

	func testTheRenameMovesTheBundleAndNeverReplacesOne() throws {
		let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
		try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: root) }
		let from = root.appendingPathComponent(Identifiers.MacosFormer.bundle)
		let to = root.appendingPathComponent(Identifiers.App.bundle)
		try FileManager.default.createDirectory(at: from.appendingPathComponent("Contents"), withIntermediateDirectories: true)
		XCTAssertNil(FormerIdentityMigration.renameBundle(from: from.path, to: to.path))
		XCTAssertTrue(FileManager.default.fileExists(atPath: to.appendingPathComponent("Contents").path))
		XCTAssertFalse(FileManager.default.fileExists(atPath: from.path), "only one bundle stays")
		try FileManager.default.createDirectory(at: from, withIntermediateDirectories: true)
		XCTAssertNotNil(FormerIdentityMigration.renameBundle(from: from.path, to: to.path), "an existing target is never replaced")
		XCTAssertTrue(FileManager.default.fileExists(atPath: to.appendingPathComponent("Contents").path))
	}

	func testPreferencesAreCopiedWithoutReplacingNewerValues() {
		let formerDomain = "FormerIdentityMigrationTests.former-" + UUID().uuidString
		let currentDomain = "FormerIdentityMigrationTests.current-" + UUID().uuidString
		let user = kCFPreferencesCurrentUser, host = kCFPreferencesAnyHost
		defer {
			for domain in [formerDomain, currentDomain] {
				for key in ["channel", "kept", kHammerspoonConfigKey] {
					CFPreferencesSetValue(key as CFString, nil, domain as CFString, user, host)
				}
				CFPreferencesSynchronize(domain as CFString, user, host)
			}
		}
		CFPreferencesSetValue("channel" as CFString, "dev" as CFString, formerDomain as CFString, user, host)
		CFPreferencesSetValue("kept" as CFString, "old" as CFString, formerDomain as CFString, user, host)
		CFPreferencesSetValue(kHammerspoonConfigKey as CFString, "/old/init.lua" as CFString, formerDomain as CFString, user, host)
		CFPreferencesSetValue("kept" as CFString, "new" as CFString, currentDomain as CFString, user, host)
		CFPreferencesSynchronize(formerDomain as CFString, user, host)
		CFPreferencesSynchronize(currentDomain as CFString, user, host)
		let copied = FormerIdentityMigration.copyPreferences(
			from: formerDomain, to: currentDomain, skipping: FormerIdentityMigration.launcherOwnedKeys)
		XCTAssertEqual(copied, 1)
		XCTAssertEqual(CFPreferencesCopyValue("channel" as CFString, currentDomain as CFString, user, host) as? String, "dev")
		XCTAssertEqual(CFPreferencesCopyValue("kept" as CFString, currentDomain as CFString, user, host) as? String, "new")
		XCTAssertNil(CFPreferencesCopyValue(kHammerspoonConfigKey as CFString, currentDomain as CFString, user, host),
			"the launcher writes the config path itself")
	}
}
