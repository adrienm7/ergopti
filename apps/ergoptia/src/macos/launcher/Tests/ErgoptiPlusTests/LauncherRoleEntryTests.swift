// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LauncherRoleEntryTests.swift

// ==============================================================================
// MODULE: Launcher Role Entry Tests
// DESCRIPTION:
// The real launcher started in each of its headless roles with a request that
// role refuses before it touches anything: it ends with its own status, and no
// interface starts. What a role starts inherits the private creation mask.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LauncherRoleEntryTests: XCTestCase {
	private var home: URL!

	override func setUpWithError() throws {
		home = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("roles " + UUID().uuidString)
		try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: home) }

	/// The role's status, its input closed and its home a folder of the test.
	private func status(_ arguments: [String]) throws -> Int32? {
		let role = try LauncherRoleProcess(arguments, errors: home.appendingPathComponent("errors").path,
			changes: ["HOME": home.path, "CFFIXED_USER_HOME": home.path])
		role.hangUp()
		_ = role.rest()
		return role.exit()
	}

	func testEachRoleRefusesAWrongRequestWithItsOwnStatus() throws {
		let refused: [(String, Int32)] = [
			// The words the driver starts them with.
			("--upgrade-input-sources", 64), ("--select-input-source", 64), ("--select-input-source-by-name", 64),
			(kKeyboardSourceProbeFlag, 64),
			(kNumberRowSourceProbeFlag, 64), ("--login-startup", 64), (InputMonitoringAccessWorker.flag, 64),
			(PrivacyAccessWorker.flag, 64), (UninstallWorker.keepDataFlag, 64),
			(kKeychainTokenReadFlag, KeychainTokenWorkerExit.invalidArguments.rawValue),
			(ManagedProxyRouteWorker.flag, ManagedProxyRouteWorker.usageExit), (ManagedBootstrapDownload.flag, 64),
			// A test's build is not the signed application: these refuse before any prompt or process.
			(OwnedRuntimeInstallMainOperation.flag, 77),
			(OwnedRuntimeInstallMainOperation.repairFlag, 77), (InstalledPhysicalSourceBridge.role, 77),
		]
		for (flag, expected) in refused { XCTAssertEqual(try status([flag]), expected, flag) }
	}

	func testWhatARoleStartsCreatesPrivateFiles() throws {
		let source = home.appendingPathComponent("config"), content = Data("x\n".utf8)
		try content.write(to: source)
		let request: [String: Any] = ["version": 1, "executable": "/bin/sh", "arguments": ["-c", "umask > \"$0/mask\"", home.path],
			"source_path": source.path, "source_sha256": SHA256.hash(data: content).map { String(format: "%02x", $0) }.joined()]
		let former = umask(0o022)
		defer { _ = umask(former) }
		let guardian = try LauncherRoleProcess(["--owned-program-guardian"], socket: true)
		guardian.say(String(decoding: try JSONSerialization.data(withJSONObject: request), as: UTF8.self) + "\n")
		XCTAssertEqual(guardian.next(), "V1 HELD")
		guardian.say("ACTIVATE\n")
		XCTAssertEqual(guardian.rest(), ["V1 ACTIVE", "V1 RETIRED 0"])
		XCTAssertEqual(guardian.exit(), 0)
		XCTAssertEqual(try String(contentsOf: home.appendingPathComponent("mask"), encoding: .utf8), "0077\n")
	}
}
#endif
