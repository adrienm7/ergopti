// Tests/ErgoptiPlusTests/UserOwnedLocationLeftoverNoticeTests.swift

// ==============================================================================
// MODULE: User-Owned Location Leftover Notice Tests
// DESCRIPTION:
// What the running bundle says of itself, what the leftover notice remembers
// between two starts, the name the driver reads, and the silence of the system
// tools the move runs.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class UserOwnedLocationLeftoverNoticeTests: XCTestCase {
	private typealias Relocation = UserOwnedLocationRelocation
	private var folder: URL!, suite = ""
	private var applications: URL { folder.appendingPathComponent("Applications") }
	private var shared: String { applications.appendingPathComponent(Identifiers.App.bundle).path }

	override func setUpWithError() throws {
		folder = try OwnedRuntimeFixtureDirectory.create(); suite = "leftover " + UUID().uuidString
		try FileManager.default.createDirectory(at: applications, withIntermediateDirectories: true)
	}
	override func tearDownWithError() throws {
		chmod(applications.path, 0o755)
		UserDefaults.standard.removePersistentDomain(forName: suite)
		try FileManager.default.removeItem(at: folder)
	}

	/// The user's copy starting beside a shared copy this account can neither update nor remove.
	private func start(versions: [String?]) throws -> Relocation.Start {
		let own = Relocation.targetPath(home: folder.path)
		var start = Relocation.Start(path: own, identifier: kErgoptiBundleId, version: "100")
		start.home = folder.path; start.applications = applications.path
		start.defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
		var left = versions
		start.record = { _ in .init(identifier: kErgoptiBundleId, version: left.isEmpty ? nil : left.removeFirst(), updatableByUser: false) }
		start.log = { _ in }
		XCTAssertEqual(chmod(applications.path, 0o555), 0)
		return start
	}

	func testTheNoticeAlreadyShownIsNotShownAgainByAnotherStart() throws {
		let start = try start(versions: ["99", "99"])
		// The key is what an earlier version of the app wrote: it must be read back under the same name.
		start.defaults.set(shared + "@99", forKey: "UserOwnedLocationRelocation.announcedLeftover")
		Relocation.retireLeftover(start)
		XCTAssertNotEqual(Relocation.leftoverToAnnounce, shared)
	}

	func testACopyWhoseBuildCannotBeReadAgainIsStillAnnounced() throws {
		let start = try start(versions: ["99"])
		Relocation.retireLeftover(start)
		XCTAssertEqual(Relocation.leftoverToAnnounce, shared)
		XCTAssertEqual(start.defaults.string(forKey: "UserOwnedLocationRelocation.announcedLeftover"), shared + "@unknown")
	}

	func testTheRunningBundleSaysItsBuildAndLooksInApplications() throws {
		let bundle = folder.appendingPathComponent(Identifiers.App.bundle)
		let contents = bundle.appendingPathComponent("Contents")
		try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
		let fields = ["CFBundleIdentifier": kErgoptiBundleId, "CFBundleVersion": "4321"]
		try PropertyListSerialization.data(fromPropertyList: fields, format: .xml, options: 0)
			.write(to: contents.appendingPathComponent("Info.plist"))
		let start = Relocation.Start(bundle: try XCTUnwrap(Bundle(url: bundle)))
		XCTAssertEqual(start.version, "4321")
		XCTAssertEqual(start.identifier, kErgoptiBundleId)
		XCTAssertEqual(start.applications, "/Applications")
	}

	func testTheDriverReadsTheUpdatableAnswerUnderItsName() {
		// updater/engine/release_installer.lua reads this variable: the two sides must name it alike.
		XCTAssertEqual(kBundleUpdatableEnvironment, "ERGOPTI_LAUNCHER_BUNDLE_UPDATABLE")
	}

	func testAToolsOutputNeverReachesTheLaunchersStreams() throws {
		let capture = Pipe()
		fflush(nil)
		let saved = (dup(STDOUT_FILENO), dup(STDERR_FILENO))
		XCTAssertGreaterThanOrEqual(min(saved.0, saved.1), 0)
		dup2(capture.fileHandleForWriting.fileDescriptor, STDOUT_FILENO)
		dup2(capture.fileHandleForWriting.fileDescriptor, STDERR_FILENO)
		let answer = Relocation.run("/bin/sh", ["-c", "echo ergopti-out; echo ergopti-err >&2"])
		dup2(saved.0, STDOUT_FILENO); dup2(saved.1, STDERR_FILENO)
		close(saved.0); close(saved.1)
		try capture.fileHandleForWriting.close()
		let written = String(decoding: try capture.fileHandleForReading.readToEnd() ?? Data(), as: UTF8.self)
		XCTAssertNil(answer)
		XCTAssertFalse(written.contains("ergopti-"), written)
	}
}
