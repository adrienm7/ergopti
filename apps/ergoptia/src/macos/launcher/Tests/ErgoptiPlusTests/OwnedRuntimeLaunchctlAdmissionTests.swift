// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeLaunchctlAdmissionTests.swift

// ==============================================================================
// MODULE: Owned Runtime Launchctl Admission Tests
// DESCRIPTION:
// The installer runs launchctl as root: the closed commands reach it whole, one
// that never answers is an error, and a program that is not the system's own is
// never started.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeLaunchctlAdmissionTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private var folder: URL!
	private var tool: String { folder.appendingPathComponent("tool").path }

	override func setUpWithError() throws { folder = try OwnedRuntimeFixtureDirectory.create(); try write("printf '%s|' \"$@\"; exit 5") }
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }
	private func write(_ script: String) throws {
		try? FileManager.default.removeItem(atPath: tool)
		try Data(("#!/bin/sh\n" + script + "\n").utf8).write(to: URL(fileURLWithPath: tool))
		XCTAssertEqual(chmod(tool, 0o755), 0)
	}
	private func program(timeout: TimeInterval = 20) -> OwnedRuntimeCoreLaunchctl.Program {
		.init(path: tool, timeout: timeout, protected: false, admission: { _, _ in })
	}

	func testEachCommandOfTheOwnedServicesReachesLaunchctl() throws {
		let core = Identifiers.ServiceLabels.macosCore, keyboard = Identifiers.ServiceLabels.macosVirtualHid
		for arguments in [["print", "system/" + core], ["bootout", "system/" + core], ["kickstart", "system/" + core], ["print", "system/" + keyboard],
						  ["bootstrap", "system", "/Library/LaunchDaemons/\(core).plist"], ["bootstrap", "system", "/Library/LaunchDaemons/\(keyboard).plist"]] {
			let observed = try OwnedRuntimeCoreLaunchctl.run(arguments: arguments, by: program())
			XCTAssertEqual(observed.status, 5)
			XCTAssertEqual(String(decoding: observed.bytes, as: UTF8.self), arguments.map { $0 + "|" }.joined())
		}
		XCTAssertThrowsError(try OwnedRuntimeCoreLaunchctl.run(arguments: ["remove", core], by: program())) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .source)
		}
	}

	func testACommandThatNeverAnswersIsAnError() throws {
		try write("exec sleep 60")
		XCTAssertThrowsError(try OwnedRuntimeCoreLaunchctl.run(arguments: ["print", "system/" + Identifiers.ServiceLabels.macosCore], by: program(timeout: 0.3))) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .cleanupPending)
		}
	}

	private func refusal(owner: uid_t = getuid(), signed: @escaping (String) -> Bool = { _ in true }, change: (String) throws -> Void = { _ in }) throws
		-> OwnedRuntimeInstallFailure? {
		try write(":")
		let descriptor = open(tool, O_RDONLY | O_CLOEXEC)
		defer { Darwin.close(descriptor) }
		try change(tool)
		do { try OwnedRuntimeCoreLaunchctl.systemCode(path: tool, descriptor: descriptor, owner: owner, signed: signed); return nil } catch {
			return error as? OwnedRuntimeInstallFailure
		}
	}
	func testOnlyTheSystemsOwnProgramIsAdmitted() throws {
		var named: [String] = []
		XCTAssertNil(try refusal(signed: { named.append($0); return true }))
		XCTAssertEqual(named, [tool])
		XCTAssertEqual(try refusal(signed: { _ in false }), .signature)
		XCTAssertEqual(try refusal(owner: getuid() + 1), .signature, "of another user")
		for mode in [0o775, 0o757, 0o4755, 0o2755] as [mode_t] {
			XCTAssertEqual(try refusal(change: { XCTAssertEqual(chmod($0, mode), 0) }), .signature, String(mode, radix: 8))
		}
		XCTAssertEqual(try refusal(change: { XCTAssertEqual(unlink($0), 0) }), .signature, "gone")
		XCTAssertEqual(try refusal(change: { XCTAssertEqual(rename($0, $0 + "2"), 0); try Data(":".utf8).write(to: URL(fileURLWithPath: $0)) }), .signature, "replaced")
		let descriptor = open(folder.path, O_RDONLY | O_CLOEXEC)
		defer { Darwin.close(descriptor) }
		XCTAssertThrowsError(try OwnedRuntimeCoreLaunchctl.systemCode(path: folder.path, descriptor: descriptor, owner: getuid(), signed: { _ in true }), "a folder")
	}
#endif
}
