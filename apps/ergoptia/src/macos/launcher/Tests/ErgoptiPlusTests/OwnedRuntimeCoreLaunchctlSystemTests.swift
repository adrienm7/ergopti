// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCoreLaunchctlSystemTests.swift

// ==============================================================================
// MODULE: Owned Runtime Core Launchctl System Tests
// DESCRIPTION:
// The real launchctl of this Mac is admitted, and a program of the user is not,
// whoever owns it. Only a Mac can answer: Apple's signature and macOS access
// lists exist nowhere else. Nothing is started and nothing is changed.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCoreLaunchctlSystemTests: XCTestCase {
	private typealias Launchctl = OwnedRuntimeCoreLaunchctl
	private func opened<T>(_ path: String, _ body: (Int32) throws -> T) throws -> T {
		let descriptor = Darwin.open(path, O_RDONLY | O_CLOEXEC)
		XCTAssertGreaterThanOrEqual(descriptor, 0)
		defer { Darwin.close(descriptor) }
		return try body(descriptor)
	}
	private func withProgram(_ body: (String) throws -> Void) throws {
		let folder = try OwnedRuntimeFixtureDirectory.create()
		defer { XCTAssertNoThrow(try FileManager.default.removeItem(at: folder)) }
		let path = folder.appendingPathComponent("launchctl").path
		try Data("#!/bin/sh\n".utf8).write(to: URL(fileURLWithPath: path))
		XCTAssertEqual(chmod(path, 0o755), 0)
		try body(path)
	}

	func testTheSystemsLaunchctlIsAdmitted() throws {
		let path = Launchctl.Program().path
		XCTAssertNoThrow(try opened(path) { try Launchctl.systemCode(path: path, descriptor: $0) })
		XCTAssertNoThrow(try opened(path) { try Launchctl.Program().admission(path, $0) })
	}

	func testAProgramAppleDidNotSignIsRefused() throws {
		try withProgram { path in
			XCTAssertThrowsError(try opened(path) { try Launchctl.systemCode(path: path, descriptor: $0, owner: getuid()) }) {
				XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .signature)
			}
		}
	}

	func testAnAccessListThatLetsOthersInIsRefused() throws {
		try withProgram { path in
			let change = Process()
			change.executableURL = URL(fileURLWithPath: "/bin/chmod")
			change.arguments = ["+a", "everyone allow write", path]
			try change.run(); change.waitUntilExit()
			XCTAssertEqual(change.terminationStatus, 0)
			XCTAssertThrowsError(try opened(path) { try Launchctl.systemCode(path: path, descriptor: $0, owner: getuid(), signed: { _ in true }) }) {
				XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .protection)
			}
		}
	}
}
