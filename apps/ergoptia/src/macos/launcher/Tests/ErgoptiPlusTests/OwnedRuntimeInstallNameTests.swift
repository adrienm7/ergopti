// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallNameTests.swift

// ==============================================================================
// MODULE: Owned Runtime Install Name Tests
// DESCRIPTION:
// Places whose name holds what the kernel would cut or take apart: an empty
// character, where a name of C ends, and a slash. Only some versions of
// Foundation let such a name reach the installer; where none does, the test
// says so and is skipped.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstallNameTests: XCTestCase {
	private var parent: URL!

	/// The folder that a cut name would mean is really there.
	override func setUpWithError() throws {
		parent = try OwnedRuntimeFixtureDirectory.create()
		try FileManager.default.createDirectory(at: parent.appendingPathComponent("Tree"), withIntermediateDirectories: false)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: parent) }

	private func place(_ name: String) throws -> URL {
		try XCTUnwrap(URL(string: URL(fileURLWithPath: parent.path, isDirectory: false).absoluteString + "/" + name))
	}
	private func names() throws -> [String] { try FileManager.default.subpathsOfDirectory(atPath: parent.path) }

	func testANameThatWouldBeCutIsNoDestination() throws {
		let destination = try place("Copy%00rest")
		try XCTSkipUnless(destination.lastPathComponent.contains("\0"), "this Foundation keeps an empty character out of a name")
		XCTAssertEqual(installCause { _ = try OwnedRuntimeInstallScratch(destination: destination, protected: false) }, "destination")
		XCTAssertEqual(try names(), ["Tree"])
	}

	func testANameThatWouldBeTakenApartIsNoDestination() throws {
		let destination = try place("Tree%2FCopy")
		try XCTSkipUnless(destination.lastPathComponent.contains("/"), "this Foundation keeps a slash out of a name")
		XCTAssertEqual(installCause { _ = try OwnedRuntimeInstallScratch(destination: destination, protected: false) }, "destination")
		XCTAssertEqual(try names(), ["Tree"])
	}

	func testAPathThatWouldBeCutIsNoTree() throws {
		let whole = try place("Tree"), root = try place("Tree%00rest")
		XCTAssertEqual(installCause { _ = try OwnedRuntimeInstallTree(root: whole, protected: false) }, "accepted")
		try XCTSkipUnless(root.path.contains("\0"), "this Foundation keeps an empty character out of a path")
		XCTAssertEqual(installCause { _ = try OwnedRuntimeInstallTree(root: root, protected: false) }, "source-root-path")
	}
}
