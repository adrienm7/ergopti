// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeDriverProgramTests.swift

// ==============================================================================
// MODULE: Owned Runtime Driver Program Tests
// DESCRIPTION:
// Runs the administrator shell's driver step with stand-ins for the two macOS
// tools it asks: a package installs only with its pinned digest, Apple's word
// and pqrs' team, and no outcome leaves the copy behind.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeDriverProgramTests: XCTestCase {
	private typealias Operation = OwnedRuntimeInstallMainOperation
	private let trusted = "Status: signed by a developer certificate issued by Apple for distribution"
	private let team = "1. Developer ID Installer: Example (TEAM123456)"
	private var folder: URL!

	/// The SHA-256 of "package".
	private static let packageDigest = "bc4a71180870f7945155fbb02f4b0a2e3faa2a62d6d31b7039013055ed19869a"

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("driver program " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder.appendingPathComponent("work"), withIntermediateDirectories: true)
		try Data("package".utf8).write(to: folder.appendingPathComponent("it's a.pkg"))
	}

	override func tearDownWithError() throws {
		try FileManager.default.removeItem(at: folder)
	}

	private func tool(_ name: String, _ script: String) throws -> String {
		let path = folder.appendingPathComponent(name).path
		try ("#!/bin/sh\n" + script + "\n").write(toFile: path, atomically: true, encoding: .utf8)
		try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path)
		return "'" + path + "'"
	}

	/// Runs the step on the package and returns its status and what was installed.
	private func run(sha256: String? = nil, signature: [String], signatureStatus: Int = 0)
		throws -> (status: Int32, installed: String?) {
		let installed = folder.appendingPathComponent("installed")
		try? FileManager.default.removeItem(at: installed)
		let answer = signature.map { "echo '   \($0)'" }.joined(separator: "\n")
		let package = OwnedRuntimeDownloadedHelper.DriverPackage(
			path: folder.appendingPathComponent("it's a.pkg").path, sha256: sha256 ?? Self.packageDigest, team: "TEAM123456")
		let program = Operation.driverProgram(package)
			.replacingOccurrences(of: "/usr/sbin/pkgutil", with: try tool("pkgutil", answer + "\nexit \(signatureStatus)"))
			.replacingOccurrences(of: "/usr/sbin/installer", with: try tool("installer",
				"[ \"$1 $3 $4\" = '-pkg -target /' ] && /bin/cat \"$2\" > '\(installed.path)'"))
			.replacingOccurrences(of: "/private/tmp/", with: "'" + folder.path + "'/work/")
			// The other systems' cp knows no such option: it leaves extended attributes out.
			.replacingOccurrences(of: "/bin/cp -X ", with: "/bin/cp ")
		let shell = Process()
		shell.executableURL = URL(fileURLWithPath: "/bin/sh")
		shell.arguments = ["-c", program + "echo \"$task_step\" >&2"]
		let errors = Pipe()
		shell.standardError = errors
		try shell.run()
		let text = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
		shell.waitUntilExit()
		if shell.terminationStatus == 0 { XCTAssertEqual(text, "driver_package\n", "the step a failure names") }
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path + "/work"), [],
			"the root-owned copy never stays")
		return (shell.terminationStatus, try? String(contentsOf: installed, encoding: .utf8))
	}

	func testAVerifiedPackageIsInstalled() throws {
		let result = try run(signature: [trusted, team])
		XCTAssertEqual(result.status, 0)
		XCTAssertEqual(result.installed, "package")
	}

	func testAnotherDigestStopsBeforeTheSignature() throws {
		let result = try run(sha256: String(repeating: "0", count: 64), signature: [trusted, team])
		XCTAssertEqual(result.status, 78)
		XCTAssertNil(result.installed)
	}

	func testEachMissingPartOfTheSignatureStopsTheInstall() throws {
		let refused: [(String, [String], Int)] = [
			("no signature", [trusted, team], 1),
			("not issued by Apple", ["Status: no signature", team], 0),
			("another team", [trusted, "1. Developer ID Installer: Example (OTHER12345)"], 0),
			("the team further down the chain", [trusted, "2. Developer ID Installer: Example (TEAM123456)"], 0),
		]
		for (name, lines, status) in refused {
			let result = try run(signature: lines, signatureStatus: status)
			XCTAssertEqual(result.status, 79, name)
			XCTAssertNil(result.installed, name)
		}
	}

	// MARK: - The answer line

	func testATrailOfExactlyTheLimitIsKeptWhole() {
		let note = String(repeating: "a", count: 600)
		XCTAssertEqual(Operation.trailCause("OWNED_RUNTIME_INSTALL_TRAIL|" + note), note)
		XCTAssertEqual(Operation.trailCause("OWNED_RUNTIME_INSTALL_TRAIL|" + note + "b"), note)
		XCTAssertEqual(Operation.trailCause("OWNED_RUNTIME_INSTALL_TRAIL|short"), "short")
	}

	func testTheTwoTransactionsAreHandledAndNoOther() {
		XCTAssertTrue(Operation.handles(arguments: ["Main", "--request-owned-runtime-install"]))
		XCTAssertTrue(Operation.handles(arguments: ["Main", "--request-owned-runtime-repair"]))
		XCTAssertFalse(Operation.handles(arguments: ["Main", "--other"]))
	}

	func testOnlyThisTransactionsClosedLineIsRelayedAndAFullSuccessCarriesNoTrail() {
		let trail = "\nOWNED_RUNTIME_INSTALL_TRAIL|note"
		for mode in [Operation.Mode.install, .repair] {
			let success = mode.helperKind + "|1|"
				+ (mode == .install ? "files-published-services-observed-staging-retired" : "service-repaired-observed")
			XCTAssertEqual(Operation.relayedAnswer(success + trail, mode: mode), success)
			XCTAssertNil(Operation.relayedLine("X" + success.dropFirst(), mode: mode), "another kind of the same length")
		}
	}
}
