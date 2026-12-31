// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCoreServiceTrailTests.swift

// ==============================================================================
// MODULE: Owned Runtime Core Service Trail Tests
// DESCRIPTION:
// The helper writes each refusal with the check it comes from. Two different
// reasons give two different lines, so a field report tells them apart.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCoreServiceTrailTests: XCTestCase {
	private var folder: URL!
	override func setUpWithError() throws { folder = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { if let folder { try FileManager.default.removeItem(at: folder) } }

	/// The checks that refused, in the helper's own words.
	private func refusals(_ body: () throws -> Void) throws -> [String] {
		OwnedRuntimeInstallTrail.recordsRefusalsForTests = true
		defer { OwnedRuntimeInstallTrail.recordsRefusalsForTests = false }
		return try capturingInstallTrail { do { try body() } catch {} }.trail.filter { $0.hasPrefix("refused-") }
	}

	func testAMissingServiceFileIsToldFromAnEmptyOne() throws {
		let empty = folder.appendingPathComponent("empty")
		try OwnedRuntimeHelperFixture.write("", to: empty)
		let forNone = try refusals { _ = try OwnedRuntimeCoreServicePlist.fixture(file: self.folder.appendingPathComponent("none")) }
		let forEmpty = try refusals { _ = try OwnedRuntimeCoreServicePlist.fixture(file: empty) }
		XCTAssertEqual(forNone.count, 1)
		XCTAssertEqual(forEmpty.count, 1)
		XCTAssertNotEqual(forNone, forEmpty)
	}

	/// Once given back, the file itself says no: its folder is not looked at any more.
	func testAServiceFileGivenBackIsRefusedByItself() throws {
		let file = folder.appendingPathComponent("file")
		try OwnedRuntimeHelperFixture.write("service", to: file)
		let held = try OwnedRuntimeCoreServicePlist.fixture(file: file)
		XCTAssertTrue(held.retire())
		let told = try refusals { try held.verify() }
		XCTAssertEqual(told.count, 1)
		XCTAssertTrue(told[0].hasPrefix("refused-cleanupPending:OwnedRuntimeCoreServiceOwner.swift:"), told[0])
	}

	/// A program that is missing, one whose number cannot be moved, and one that cannot be listened to.
	func testAMissingProgramIsToldFromAComputerWithoutFreeNumbers() throws {
		let program = folder.appendingPathComponent("program")
		try OwnedRuntimeHelperFixture.write("#!/bin/sh\n", to: program, mode: 0o755)
		var opened = false
		func run(_ name: String) throws {
			_ = try OwnedRuntimeCoreLaunchctl.fixtureChild(path: self.folder.appendingPathComponent(name).path, arguments: [], timeout: 20) { _, _ in
				opened = true
			}
		}
		let forNone = try refusals { try run("none") }
		XCTAssertEqual(forNone.count, 1)
		var former = rlimit(), told: [String] = [], last: [String] = []
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
		defer { setrlimit(RLIMIT_NOFILE, &former) }
		// One free number more each time: the last refusal has a number for the program, and none to move it to.
		for free in 0..<60 where !opened {
			told = try refusals {
				let next = Darwin.dup(STDIN_FILENO)
				Darwin.close(next)
				var tight = former
				tight.rlim_cur = rlim_t(Int(next) + free)
				setrlimit(RLIMIT_NOFILE, &tight)
				defer { setrlimit(RLIMIT_NOFILE, &former) }
				try run("program")
			}
			if !opened { last = told }
		}
		XCTAssertTrue(opened)
		XCTAssertEqual(last.count, 1)
		XCTAssertNotEqual(last, forNone)
		XCTAssertEqual(told.count, 1)
		XCTAssertNotEqual(told, forNone, "it was there, but no number was left to listen to it")
	}
}
#endif
