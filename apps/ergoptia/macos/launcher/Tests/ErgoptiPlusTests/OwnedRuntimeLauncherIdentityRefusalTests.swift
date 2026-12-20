// Tests/ErgoptiPlusTests/OwnedRuntimeLauncherIdentityRefusalTests.swift

// ==============================================================================
// MODULE: Owned Runtime Launcher Identity Refusal Tests
// DESCRIPTION:
// Field report 2026-12-20: a CI-signed launcher moved to ~/Applications by
// UserOwnedLocationRelocation was refused by every owned-runtime check, and
// the install answered `launcher_unsigned`. The home folder above the app
// carries macOS's `group:everyone deny delete` ACL, which the launcher tree's
// anchor check read as a refusal. These tests pin that a deny-only ACL above
// an unprotected tree is admitted, that an allow entry or an ACL on the
// bundle itself is still refused with its own check, and that each publisher
// refusal is one closed token the Lua install port can read.
// ==============================================================================

import Darwin
import Foundation
import Security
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

	/// A fixture `<base>/home/<app bundle>`, whose `home` carries the given ACL entry.
	/// - Parameter entry: The `chmod +a` entry of the folder above the bundle.
	/// - Returns: The base to remove, the folder above and the bundle.
	private func fixture(home entry: String) throws -> (base: URL, home: URL, bundle: URL) {
		let base = try OwnedRuntimeFixtureDirectory.create()
		let home = base.appendingPathComponent("home", isDirectory: true)
		let bundle = home.appendingPathComponent(Identifiers.App.bundle, isDirectory: true)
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

	func testATranslocatedCopyIsRecognized() {
		XCTAssertTrue(OwnedRuntimePublisherIdentity.isTranslocated("/private/var/folders/x/y/T/AppTranslocation/ABC/d/\(Identifiers.App.bundle)"))
		XCTAssertFalse(OwnedRuntimePublisherIdentity.isTranslocated("/Users/employee/Applications/\(Identifiers.App.bundle)"))
		XCTAssertFalse(OwnedRuntimePublisherIdentity.isTranslocated("/Applications/\(Identifiers.App.bundle)"))
	}

	/// Every refusal is one closed token of `[A-Za-z0-9_-]` starting with `launcher_`: the Lua install port reads
	/// `refused|([%w_%-]+)$` and maps the part before the first `-` (keyboard/adapters/runtime/install.lua).
	func testEveryRefusalIsOneClosedToken() {
		let refusals: [OwnedRuntimePublisherRefusal] = [
			.processIdentity, .identifierMismatch, .notApplicationBundle, .translocated, .stageLocation,
			.codeUnavailable(errSecCSStaticCodeNotFound), .unsigned, .signatureInvalid(errSecCSSignatureFailed),
			.requirementMismatch, .requirementUnavailable, .leafChanged, .pathMismatch,
			.treeRefused("protection-acl-allow-entry"), .treeRefused("untraced-Error Domain=x Code=1 \"y\""),
			.executableRefused("links-2"), .imageChanged,
		]
		let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
		for refusal in refusals {
			let token = refusal.token
			XCTAssertTrue(token.hasPrefix("launcher_"), token)
			XCTAssertTrue(token.unicodeScalars.allSatisfy { allowed.contains($0) }, token)
			XCTAssertLessThanOrEqual(token.count, 40 + OwnedRuntimePublisherRefusal.detailLimit, token)
			XCTAssertFalse(refusal.explanation.isEmpty)
		}
		XCTAssertEqual(OwnedRuntimePublisherRefusal.signatureInvalid(-67054).token, "launcher_signature_invalid-status--67054")
		XCTAssertEqual(OwnedRuntimePublisherRefusal.treeRefused("protection-acl-allow-entry").token,
			"launcher_tree_refused-protection-acl-allow-entry")
		XCTAssertEqual(Set(refusals.map(\.token)).count, refusals.count, "two guards share one token")
	}

	/// Only a genuinely unsigned or ad hoc launcher reads `launcher_unsigned`.
	func testOnlyAnUnsignedLauncherReadsUnsigned() {
		XCTAssertEqual(OwnedRuntimePublisherRefusal.unsigned.token, "launcher_unsigned")
		XCTAssertNotEqual(OwnedRuntimePublisherRefusal.treeRefused("protection").token, "launcher_unsigned")
		XCTAssertNotEqual(OwnedRuntimePublisherRefusal.signatureInvalid(errSecCSSignatureFailed).token, "launcher_unsigned")
	}
}
