// Tests/ErgoptiPlusTests/UserOwnedLocationRelocationTests.swift

// ==============================================================================
// MODULE: User-Owned Location Relocation Tests
// DESCRIPTION:
// Replays the work-Mac update path: an app in a folder the account cannot
// write, or owned by another account, made Sparkle ask for an administrator
// password. The start moves it to ~/Applications, hands over to a same or
// newer copy there, replaces an older one, and never takes over a foreign
// bundle or a copy the account could not update either.
// ==============================================================================

import Darwin
import XCTest
@testable import ErgoptiPlus

final class UserOwnedLocationRelocationTests: XCTestCase {
	private let home = "/Users/employee"
	private let protected = "/Applications/" + Identifiers.App.bundle
	private var target: String { UserOwnedLocationRelocation.targetPath(home: home) }

	private func plan(_ path: String, updatable: Bool, version: String? = "100",
		identifier: String? = kErgoptiBundleId,
		existing: @escaping (String) -> UserOwnedLocationRelocation.BundleRecord? = { _ in nil })
		-> UserOwnedLocationRelocation.Plan {
		UserOwnedLocationRelocation.plan(bundlePath: path, bundleIdentifier: identifier, bundleVersion: version,
			updatableByUser: updatable, home: home, existing: existing)
	}

	private func record(_ identifier: String?, _ version: String?, updatable: Bool = true)
		-> UserOwnedLocationRelocation.BundleRecord {
		UserOwnedLocationRelocation.BundleRecord(identifier: identifier, version: version, updatableByUser: updatable)
	}

	func testTheTargetIsTheUsersApplicationsFolder() {
		XCTAssertEqual(target, "/Users/employee/Applications/" + Identifiers.App.bundle)
	}

	func testAnUpdatableBundleStaysWhereItIs() {
		XCTAssertEqual(plan(protected, updatable: true), .keep)
	}

	/// Field report 2026-12-19: an employee without administrator rights saw Sparkle's "<app> wants permission
	/// to update" password prompt for an app in /Applications. Such a bundle now moves to ~/Applications.
	func testABundleTheAccountCannotUpdateMovesToTheUsersFolder() {
		XCTAssertEqual(plan(protected, updatable: false), .install(from: protected, to: target))
	}

	func testAnotherIdentityIsNeverMoved() {
		XCTAssertEqual(plan(protected, updatable: false, identifier: "org.example.other"), .keep)
	}

	func testASameOrNewerCopyInTheUsersFolderIsStarted() {
		XCTAssertEqual(plan(protected, updatable: false) { _ in self.record(kErgoptiBundleId, "100") },
			.startExisting(target))
		XCTAssertEqual(plan(protected, updatable: false) { _ in self.record(kErgoptiBundleId, "101") },
			.startExisting(target))
	}

	func testAnOlderCopyInTheUsersFolderIsReplaced() {
		XCTAssertEqual(plan(protected, updatable: false, version: "1.10") { _ in self.record(kErgoptiBundleId, "1.9") },
			.replaceOlder(from: protected, to: target), "versions compare numerically")
	}

	func testAForeignBundleAtTheTargetBlocks() {
		guard case .blocked = plan(protected, updatable: false, existing: { _ in self.record("org.example.other", "1") })
		else { return XCTFail("a foreign bundle must never be replaced") }
	}

	func testATargetTheAccountCannotUpdateEitherBlocks() {
		guard case .blocked = plan(protected, updatable: false,
			existing: { _ in self.record(kErgoptiBundleId, "200", updatable: false) })
		else { return XCTFail("handing over to a copy that needs an administrator too would loop") }
	}

	func testTheTargetItselfNeverRelocatesOntoItself() {
		guard case .blocked = plan(target, updatable: false, existing: { _ in self.record(kErgoptiBundleId, "100") })
		else { return XCTFail("a root-owned ~/Applications copy cannot move onto itself") }
	}

	func testOwnershipMirrorsSparklesChownProbe() {
		let uid: uid_t = 501, staff: gid_t = 20, wheel: gid_t = 0
		XCTAssertTrue(UserOwnedLocationRelocation.ownershipAllowsUpdate(owner: uid, group: staff, uid: uid, groups: [staff]))
		XCTAssertFalse(UserOwnedLocationRelocation.ownershipAllowsUpdate(owner: 0, group: wheel, uid: uid, groups: [staff]),
			"a root-owned bundle needs an administrator")
		XCTAssertFalse(UserOwnedLocationRelocation.ownershipAllowsUpdate(owner: 502, group: staff, uid: uid, groups: [staff]),
			"another account's bundle needs an administrator")
		XCTAssertFalse(UserOwnedLocationRelocation.ownershipAllowsUpdate(owner: uid, group: wheel, uid: uid, groups: [staff]),
			"a group the account is not in cannot be given to the new copy")
	}

	func testARealReadOnlyFolderIsNotUpdatable() throws {
		let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		let bundle = folder.appendingPathComponent(Identifiers.App.bundle)
		try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
		defer {
			chmod(folder.path, 0o755)
			try? FileManager.default.removeItem(at: folder)
		}
		XCTAssertTrue(UserOwnedLocationRelocation.updatableByUser(bundle.path))
		XCTAssertEqual(chmod(folder.path, 0o555), 0)
		XCTAssertFalse(UserOwnedLocationRelocation.updatableByUser(bundle.path), "Sparkle could not swap the bundle")
	}

	func testTheCopyLandsAtTheTargetWithoutQuarantine() throws {
		let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		let source = folder.appendingPathComponent("source/" + Identifiers.App.bundle)
		let destination = folder.appendingPathComponent("Applications/" + Identifiers.App.bundle)
		try FileManager.default.createDirectory(at: source.appendingPathComponent("Contents"),
			withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: folder) }
		let info = source.appendingPathComponent("Contents/Info.plist")
		try Data("<plist/>".utf8).write(to: info)
		let quarantine = "0081;00000000;Safari;"
		XCTAssertEqual(setxattr(info.path, "com.apple.quarantine", quarantine, quarantine.utf8.count, 0, 0), 0)
		XCTAssertNil(UserOwnedLocationRelocation.copyBundle(from: source.path, to: destination.path))
		let copied = destination.appendingPathComponent("Contents/Info.plist").path
		XCTAssertTrue(FileManager.default.fileExists(atPath: copied))
		XCTAssertEqual(getxattr(copied, "com.apple.quarantine", nil, 0, 0, 0), -1,
			"a quarantined copy would be translocated again")
		XCTAssertNotNil(UserOwnedLocationRelocation.copyBundle(from: source.path, to: destination.path),
			"an existing target is never replaced by the copy")
		let leftovers = try FileManager.default.contentsOfDirectory(atPath: destination.deletingLastPathComponent().path)
		XCTAssertEqual(leftovers, [Identifiers.App.bundle], "no staging copy is left behind")
	}

	/// Field report 2026-12-20: after the move, Spotlight showed one app in /Applications and one in ~/Applications.
	private func leftover(running: String, version: String? = "100", held: UserOwnedLocationRelocation.BundleRecord?) -> String? {
		UserOwnedLocationRelocation.leftoverPath(bundlePath: running, bundleVersion: version, home: home) { path in
			path == self.protected ? held : nil
		}
	}

	func testTheCopyLeftInApplicationsIsNamedFromTheUsersCopy() {
		XCTAssertEqual(leftover(running: target, held: record(kErgoptiBundleId, "100", updatable: false)), protected)
		XCTAssertEqual(leftover(running: target, held: record(kErgoptiBundleId, "99", updatable: false)), protected)
	}

	func testANewerOrForeignOrUpdatableCopyIsNotALeftover() {
		XCTAssertNil(leftover(running: target, held: record(kErgoptiBundleId, "101", updatable: false)),
			"a newer /Applications copy is an upgrade the next start takes over")
		XCTAssertNil(leftover(running: target, held: record("org.example.other", "100", updatable: false)))
		XCTAssertNil(leftover(running: target, held: record(kErgoptiBundleId, "100", updatable: true)),
			"a copy the account can update is its own choice, not a relocation source")
		XCTAssertNil(leftover(running: target, held: nil))
	}

	func testOnlyTheUsersCopyLooksForALeftover() {
		XCTAssertNil(leftover(running: protected, held: record(kErgoptiBundleId, "100", updatable: false)))
		XCTAssertNil(leftover(running: "/Users/employee/Desktop/" + Identifiers.App.bundle,
			held: record(kErgoptiBundleId, "100", updatable: false)))
	}

	/// The notice for an admin-only leftover is shown once per copy and build, not at every start.
	func testTheLeftoverNoticeIsShownOncePerCopyAndBuild() {
		let marker = protected + "@100"
		XCTAssertTrue(UserOwnedLocationRelocation.needsAnnouncement(marker, announced: nil))
		XCTAssertFalse(UserOwnedLocationRelocation.needsAnnouncement(marker, announced: marker))
		XCTAssertTrue(UserOwnedLocationRelocation.needsAnnouncement(protected + "@101", announced: marker))
	}
}
