// Tests/ErgoptiPlusTests/OwnedRuntimeLauncherIdentityRefusalTests.swift

// ==============================================================================
// MODULE: Owned Runtime Launcher Identity Refusal Tests
// DESCRIPTION:
// Field report 2026-12-20: a CI-signed launcher moved to ~/Applications by
// UserOwnedLocationRelocation was refused by every owned-runtime check, and
// the install answered `launcher_unsigned`. The home folder above the app
// carries macOS's `group:everyone deny delete` ACL, which the launcher tree's
// anchor check read as a refusal. These tests pin that a deny-only ACL above
// an unprotected tree is admitted, and that an allow entry or an ACL on the
// bundle itself is still refused with its own check.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeLauncherIdentityRefusalTests: XCTestCase {
	private struct ChmodFailure: Error { let status: Int32 }

	/// Applies `chmod <arguments> <path>` with the system tool, which owns the ACL text syntax.
	private func chmod(_ arguments: [String], _ path: URL) throws {
		let process = Process()
		process.executableURL = URL(fileURLWithPath: "/bin/chmod")
		process.arguments = arguments + [path.path]
		try process.run(); process.waitUntilExit()
		guard process.terminationStatus == 0 else { throw ChmodFailure(status: process.terminationStatus) }
	}

	/// A fixture `<base>/home/Ergoptia.app`, whose `home` carries the given ACL entry.
	/// - Parameter entry: The `chmod +a` entry of the folder above the bundle.
	/// - Returns: The base to remove, the folder above and the bundle.
	private func fixture(home entry: String) throws -> (base: URL, home: URL, bundle: URL) {
		let base = try OwnedRuntimeFixtureDirectory.create()
		let home = base.appendingPathComponent("home", isDirectory: true)
		let bundle = home.appendingPathComponent("Ergoptia.app", isDirectory: true)
		try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
		try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home.path)
		try chmod(["+a", entry], home)
		return (base, home, bundle)
	}

	/// Removes the ACLs first: `everyone deny delete` would keep the fixture folder.
	private func remove(_ paths: (base: URL, home: URL, bundle: URL)) {
		try? chmod(["-N"], paths.bundle)
		try? chmod(["-N"], paths.home)
		try? FileManager.default.removeItem(at: paths.base)
	}

	/// The macOS home folder's own ACL: it only takes the delete right away, so it cannot let anyone replace the app.
	func testTheHomeFolderDenyDeleteACLAboveTheLauncherIsAdmitted() throws {
		let paths = try fixture(home: "everyone deny delete")
		defer { remove(paths) }
		let tree = try OwnedRuntimeInstallTree(root: paths.bundle, protected: false, includeChildren: false)
		defer { _ = tree.releaseOwnedDescriptors() }
		XCTAssertNoThrow(try tree.verifyAnchor(), "a deny-only ACL above the bundle refused the launcher in ~/Applications")
	}

	func testAnAllowEntryAboveTheLauncherIsRefusedWithItsCheck() throws {
		let paths = try fixture(home: "everyone allow add_file,delete_child")
		defer { remove(paths) }
		let tree = try OwnedRuntimeInstallTree(root: paths.bundle, protected: false, includeChildren: false)
		defer { _ = tree.releaseOwnedDescriptors() }
		OwnedRuntimeInstallTrail.clearLastRefusal()
		XCTAssertThrowsError(try tree.verifyAnchor()) { error in
			XCTAssertEqual(error as? OwnedRuntimeInstallFailure, .protection)
		}
		XCTAssertEqual(OwnedRuntimeInstallTrail.lastRefusal(or: OwnedRuntimeInstallFailure.protection), "protection-acl-allow-entry")
	}

	func testAnACLOnTheBundleItselfIsStillRefused() throws {
		let paths = try fixture(home: "everyone deny delete")
		defer { remove(paths) }
		try chmod(["+a", "everyone deny delete"], paths.bundle)
		OwnedRuntimeInstallTrail.clearLastRefusal()
		XCTAssertThrowsError(try OwnedRuntimeInstallTree(root: paths.bundle, protected: false, includeChildren: false)) { error in
			XCTAssertEqual(error as? OwnedRuntimeInstallFailure, .protection)
		}
		XCTAssertEqual(OwnedRuntimeInstallTrail.lastRefusal(or: OwnedRuntimeInstallFailure.protection), "protection-acl-entries")
	}
}
