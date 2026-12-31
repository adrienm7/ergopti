// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimePublisherFixture.swift

// ==============================================================================
// MODULE: Owned Runtime Publisher Fixture
// DESCRIPTION:
// A launcher bundle on the disk and a system that finds everything about it in
// order: the tests break one answer at a time.
// ==============================================================================

import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimePublisherFixture {
	let parent: URL, bundle: URL, program: URL
	let leaf = Data("one signer".utf8)
	/// What the signing information of the launcher holds.
	var fields: [String: Any] = [:]

	init() throws {
		parent = try OwnedRuntimeFixtureDirectory.create()
		bundle = parent.appendingPathComponent("Launcher.app")
		program = bundle.appendingPathComponent("Contents/MacOS/Launcher")
		try FileManager.default.createDirectory(at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
		try writeProgram()
	}
	func remove() throws { try FileManager.default.removeItem(at: parent) }

	func writeProgram() throws {
		try? FileManager.default.removeItem(at: program)
		try Data("program".utf8).write(to: program)
		XCTAssertEqual(chmod(program.path, 0o755), 0)
	}

	/// Every answer in order, for a user who is not root.
	func surroundings() -> OwnedRuntimePublisherIdentity.Surroundings {
		fields = Self.fields(Identifiers.BundleIds.launcher, program: program)
		var here = OwnedRuntimePublisherIdentity.Surroundings()
		here.users = { (501, 501) }
		here.principal = { OwnedRuntimeFixtureCode.answer() }
		here.system.staticCode = { OwnedRuntimeFixtureCode.file(of: $0) }
		here.bundle = { [bundle] in bundle }
		here.identifier = { Identifiers.BundleIds.launcher }
		here.executable = { [program] in program }
		here.path = { [bundle] _ in bundle }
		here.system.file = { _, _ in errSecSuccess }
		here.system.running = { _, _ in errSecSuccess }
		here.system.information = { _ in (errSecSuccess, self.fields) }
		here.system.certificate = { [leaf] _ in leaf }
		return here
	}
	/// The signing information of a certified program.
	static func fields(_ identifier: String, program: URL) -> [String: Any] {
		[kSecCodeInfoIdentifier as String: identifier, kSecCodeInfoCMS as String: Data([1]),
		 kSecCodeInfoFlags as String: NSNumber(value: UInt32(0)), kSecCodeInfoMainExecutable as String: program as URL]
	}
}
