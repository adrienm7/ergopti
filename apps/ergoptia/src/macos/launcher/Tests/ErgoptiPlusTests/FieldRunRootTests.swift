// Tests/ErgoptiPlusTests/FieldRunRootTests.swift
// The installed app hands its Lua a field-run clone only when the collector named a real clone of this user.
import Foundation
import XCTest
@testable import ErgoptiPlus

final class FieldRunRootTests: XCTestCase {
	func testOnlyAnOwnCloneWithTheDeclarationReachesTheChild() throws {
		let clone = FileManager.default.temporaryDirectory.appendingPathComponent("field-run-" + UUID().uuidString)
		defer { try? FileManager.default.removeItem(at: clone) }
		let data = clone.appendingPathComponent("\(RepoPaths.ergoptiaMacos)/diagnostics/data")
		try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
		try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: clone.path)
		let key = Identifiers.FieldReport.environment
		let base = ["PATH": "/usr/bin", key: clone.path]
		XCTAssertNil(launcherChildEnvironment(base: base, launcherPid: 7, launcherBundleId: nil)[key], "no declaration yet")
		try Data("{}".utf8).write(to: data.appendingPathComponent("field_run.json"))
		XCTAssertEqual(launcherChildEnvironment(base: base, launcherPid: 7, launcherBundleId: nil)[key], clone.path)
		for bad in ["relative/path", clone.path + "/", clone.path + "/../" + clone.lastPathComponent, "/nonexistent-clone"] {
			XCTAssertNil(launcherChildEnvironment(base: ["PATH": "/usr/bin", key: bad], launcherPid: 7, launcherBundleId: nil)[key], bad)
		}
		try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: clone.path)
		XCTAssertNil(launcherChildEnvironment(base: base, launcherPid: 7, launcherBundleId: nil)[key], "a world-writable folder is refused")
		XCTAssertNil(launcherChildEnvironment(base: ["PATH": "/usr/bin"], launcherPid: 7, launcherBundleId: nil)[key])
	}
}

/// The generated path constants name folders of this checkout, and the walk to
/// the repository starts from the file that asks for it.
final class RepoPathsTests: XCTestCase {
	func testRootHoldsTheManifestAndItsFolders() throws {
		let root = try XCTUnwrap(RepoPaths.root())
		XCTAssertTrue(#filePath.hasPrefix(root.path + "/"))
		var isFolder: ObjCBool = false
		let tests = root.appendingPathComponent(RepoPaths.toolsTest).path
		XCTAssertTrue(FileManager.default.fileExists(atPath: tests, isDirectory: &isFolder) && isFolder.boolValue)
		let manifest = try Data(contentsOf: root.appendingPathComponent(RepoPaths.manifest))
		XCTAssertNotNil(try JSONSerialization.jsonObject(with: manifest) as? [String: Any])
	}

	func testNoRootAboveAFolderOutsideACheckout() {
		XCTAssertNil(RepoPaths.root(above: "/usr/bin/true"))
	}
}
