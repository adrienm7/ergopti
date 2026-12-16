// Tests/ErgoptiPlusTests/FormerIdentityMigrationTests.swift

// ==============================================================================
// MODULE: Former Identity Migration Tests
// DESCRIPTION:
// Replays the 1.1.x to 1.2.0 path: Sparkle leaves the new build at the former
// bundle name, the first start renames it without ever replacing a bundle, and
// the former preferences are copied once without overwriting a newer value.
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

	func testASparkleUpdatedFormerBundleIsRenamedBesideItself() {
		let plan = FormerIdentityMigration.bundlePlan(bundlePath: former, bundleIdentifier: kErgoptiBundleId) { _ in false }
		XCTAssertEqual(plan, .rename(from: former, to: renamed))
	}

	func testTheNewNameIsKept() {
		let plan = FormerIdentityMigration.bundlePlan(bundlePath: renamed, bundleIdentifier: kErgoptiBundleId) { _ in false }
		XCTAssertEqual(plan, .keep)
	}

	func testAnotherIdentityUnderTheFormerNameIsNeverRenamed() {
		let plan = FormerIdentityMigration.bundlePlan(
			bundlePath: former, bundleIdentifier: Identifiers.MacosFormer.launcherBundleId) { _ in false }
		XCTAssertEqual(plan, .keep, "a real 1.1.x bundle is not this build")
	}

	func testAnExistingTargetBlocksTheRename() {
		let plan = FormerIdentityMigration.bundlePlan(bundlePath: former, bundleIdentifier: kErgoptiBundleId) {
			$0 == self.renamed
		}
		guard case .blocked = plan else { return XCTFail("expected a refusal, got \(plan)") }
	}

	func testATranslocatedCopyIsNotRenamed() {
		let path = "/private/var/folders/x/AppTranslocation/ABC/d/" + Identifiers.MacosFormer.bundle
		let plan = FormerIdentityMigration.bundlePlan(bundlePath: path, bundleIdentifier: kErgoptiBundleId) { _ in false }
		guard case .blocked = plan else { return XCTFail("expected a refusal, got \(plan)") }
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
