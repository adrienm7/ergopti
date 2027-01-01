// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallExtendedACLTests.swift

// ==============================================================================
// MODULE: Owned Runtime Install Extended ACL Tests
// DESCRIPTION:
// Needs a Mac: the access lists of its files. One given to a file of an install,
// to a folder above it or to its ledger stops the install, except the list of
// refusals every home folder carries.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstallExtendedACLTests: XCTestCase {
	private struct ChmodFailure: Error { let status: Int32, words: String }
	private let deny = "everyone deny delete"
	private var parent: URL!, fixture: OwnedRuntimeJournalFixture!
	private var root: URL { parent.appendingPathComponent("above/Tree") }

	override func setUpWithError() throws {
		parent = try OwnedRuntimeFixtureDirectory.create()
		try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
		try Data("main".utf8).write(to: root.appendingPathComponent("main"))
		fixture = try OwnedRuntimeJournalFixture()
	}
	/// The lists go first: a refusal to delete would keep the folders.
	override func tearDownWithError() throws {
		for folder in [parent, fixture?.parent].compactMap({ $0 }) { try chmod(["-R", "-N"], folder) }
		fixture = nil
		if let parent { try FileManager.default.removeItem(at: parent) }
	}

	/// Applies `chmod <arguments> <path>` with the system tool, which owns the text of an access list.
	private func chmod(_ arguments: [String], _ url: URL, lines: String = "") throws {
		let process = Process(), input = Pipe(), errors = Pipe()
		process.executableURL = URL(fileURLWithPath: "/bin/chmod")
		process.arguments = arguments + [url.path]
		process.standardInput = input
		process.standardError = errors
		try process.run()
		try input.fileHandleForWriting.write(contentsOf: Data(lines.utf8))
		try input.fileHandleForWriting.close()
		let words = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
		process.waitUntilExit()
		guard process.terminationStatus == 0 else { throw ChmodFailure(status: process.terminationStatus, words: words) }
	}

	func testAnyListOnAPinnedFileIsRefusedByBothChecks() throws {
		let held = try OwnedRuntimeInstallTree(root: root, protected: false)
		for entry in [deny, "everyone allow read"] {
			try chmod(["+a", entry], root)
			XCTAssertEqual(installCause { try held.verifyAnchor() }, "protection-acl-entries", entry)
			XCTAssertEqual(installCause { _ = try OwnedRuntimeInstallTree(root: root, protected: false) }, "protection-acl-entries", entry)
			try chmod(["-N"], root)
		}
		try chmod(["+a", deny], root.appendingPathComponent("main"))
		XCTAssertEqual(installCause { _ = try OwnedRuntimeInstallTree(root: root, protected: false) }, "protection-acl-entries")
	}

	/// Gives this folder the longest list of refusals the system's tool takes: it answers « Too many entries » from a
	/// number that it does not document, at most the 128 a file carries.
	/// - Returns: How many entries it took.
	private func refuseAtLength(_ folder: URL) throws -> Int {
		var count = 128
		while true {
			do { try chmod(["-E"], folder, lines: String(repeating: deny + "\n", count: count)); return count }
			catch let failure as ChmodFailure where failure.words.contains("Too many entries") && count > 1 { count -= 1 }
		}
	}

	/// Every entry is read, up to the most the system's tool gives a file.
	func testALongListOfRefusalsAboveIsAdmittedAndOnePermissionAtItsEndIsNot() throws {
		let above = root.deletingLastPathComponent(), held = try OwnedRuntimeInstallTree(root: root, protected: false)
		XCTAssertGreaterThan(try refuseAtLength(above), 2)
		XCTAssertEqual(installCause { try held.verifyAnchor() }, "accepted")
		try chmod(["-E"], above, lines: String(repeating: deny + "\n", count: 2) + "everyone allow add_file\n")
		XCTAssertEqual(installCause { try held.verifyAnchor() }, "protection-acl-allow-entry")
	}

	func testAListOnTheLedgerOrOnARecordedFileStopsTheJournal() throws {
		for place in ["ledger", "receipt", "App"] {
			try chmod(["-R", "-N"], fixture.parent)
			fixture = try OwnedRuntimeJournalFixture()
			let journal = try fixture.begin()
			let url = place == "ledger" ? fixture.ledger : fixture.stageURL.appendingPathComponent(place)
			try chmod(["+a", "everyone allow read"], url)
			assertJournalRefuses(.protection, place) { try journal.retireUnpublished() }
			XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), place)
		}
	}

	func testAListOnAPublishedFileStopsItsAcknowledgment() throws {
		for place in ["", "/App", "/receipt"] {
			try chmod(["-R", "-N"], fixture.parent)
			fixture = try OwnedRuntimeJournalFixture()
			let journal = try fixture.begin(), runtime = fixture.parent.appendingPathComponent("Runtime")
			try journal.beginPublication()
			XCTAssertEqual(Darwin.rename(fixture.stageURL.path, runtime.path), 0)
			try chmod(["+a", "everyone allow read"], URL(fileURLWithPath: runtime.path + place))
			assertJournalRefuses(.protection, place) { try journal.fixtureFinishPublished() }
			XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.ledger.path), place)
		}
	}

	func testANewFileWithAListIsNotRecorded() throws {
		let journal = try fixture.begin()
		try fixture.makeFile("late")
		try chmod(["+a", "everyone allow read"], fixture.stageURL.appendingPathComponent("late"))
		assertJournalRefuses(.protection) { try fixture.record("late", in: journal) }
	}

	/// The folders of the system belong to the administrator all the way up.
	func testAFolderOfTheSystemIsAProtectedTree() throws {
		let tree = try OwnedRuntimeInstallTree(root: URL(fileURLWithPath: "/usr/bin"), protected: true, includeChildren: false)
		XCTAssertEqual(installCause { try tree.verifyAnchor(); try tree.verify() }, "accepted")
	}
}
#endif
