// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeDownloadEdgeTests.swift

// ==============================================================================
// MODULE: Owned Runtime Download Edge Tests
// DESCRIPTION:
// Each field that names a kept download, changed alone: a home folder, a
// version, a digest, a package name or a team that could lead the administrator
// install elsewhere is refused before anything is read.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeDownloadEdgeTests: XCTestCase {
	private typealias Helper = OwnedRuntimeDownloadedHelper
	private let digest = String(repeating: "0123456789abcdef", count: 4)
	private var home: URL!

	override func setUpWithError() throws { home = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: home) }

	private func refusal(version: String = "1.0", sha256: String? = nil, home: String? = nil) -> Helper.Refusal? {
		let pin = Helper.Pin(version: version, sha256: sha256 ?? digest)
		guard case .failure(let refusal) = Helper.locate(pin: pin, home: home ?? self.home.path) else { return nil }
		return refusal
	}

	/// Writes a complete download of version 1.0 and returns its folder.
	private func keepDownload() throws -> URL {
		let folder = home.appendingPathComponent(Helper.artifactHomeRelative + "/1.0")
		try FileManager.default.createDirectory(
			at: folder.appendingPathComponent("payload/" + Helper.helperName), withIntermediateDirectories: true)
		try Data((digest + "\n").utf8).write(to: folder.appendingPathComponent("receipt"))
		return folder
	}

	func testAHomeFolderThatCannotBeOneLineIsRefused() {
		for home in ["", "relative", "/a\0b", "/a\nb"] {
			XCTAssertEqual(refusal(home: home), .accountUnavailable, home.debugDescription)
			XCTAssertNil(Helper.driverPackage(manifest: Data("{}".utf8), home: home))
		}
	}

	func testAVersionNeverLeavesItsFolder() {
		for version in ["", ".", "..", "1..0", "a/b", "1 0", "é", "٣", "1_0"] {
			XCTAssertEqual(refusal(version: version), .unpinned, version)
		}
		for version in ["1.0", "1.0-dev.2+b", "z9"] {
			XCTAssertEqual(refusal(version: version), .downloadAbsent, version)
		}
	}

	func testADigestIsSixtyFourLowercaseHexadecimalCharacters() {
		let stem = String(digest.dropLast())
		for last in ["/", ":", "`", "g", "A", "F", ""] {
			XCTAssertEqual(refusal(sha256: stem + last), .unpinned, last)
		}
		XCTAssertEqual(refusal(sha256: digest + "0"), .unpinned)
		for last in ["0", "9", "a", "f"] { XCTAssertEqual(refusal(sha256: stem + last), .downloadAbsent, last) }
	}

	func testAKeptDownloadGivesAFolderAndClosesItsReceipt() throws {
		_ = try keepDownload()
		let next = Darwin.open("/dev/null", O_RDONLY)
		Darwin.close(next)
		let located = try Helper.locate(pin: .init(version: "1.0", sha256: digest), home: home.path).get()
		XCTAssertTrue(located.hasDirectoryPath)
		XCTAssertLessThan(fcntl(next, F_GETFD), 0, "the receipt is closed once read")
	}

	/// A program started without standard input opens the receipt as descriptor 0.
	func testTheReceiptIsReadAsDescriptorZeroToo() throws {
		_ = try keepDownload()
		let input = dup(STDIN_FILENO)
		Darwin.close(STDIN_FILENO)
		let refused = refusal()
		if input >= 0 {
			dup2(input, STDIN_FILENO)
			Darwin.close(input)
		}
		XCTAssertNil(refused)
	}

	func testAPipeOrAFolderInPlaceOfTheReceiptIsRefused() throws {
		let receipt = try keepDownload().appendingPathComponent("receipt")
		try FileManager.default.removeItem(at: receipt)
		try FileManager.default.createDirectory(at: receipt, withIntermediateDirectories: false)
		XCTAssertEqual(refusal(), .receiptMismatch)
		try FileManager.default.removeItem(at: receipt)
		XCTAssertEqual(mkfifo(receipt.path, 0o600), 0)
		let pipe = Darwin.open(receipt.path, O_RDWR)
		defer { Darwin.close(pipe) }
		XCTAssertEqual(refusal(), .receiptMismatch)
	}

	func testALinkedPayloadIsNotTheDownload() throws {
		let folder = try keepDownload()
		let payload = folder.appendingPathComponent("payload"), moved = folder.appendingPathComponent("moved")
		try FileManager.default.moveItem(at: payload, to: moved)
		try FileManager.default.createSymbolicLink(at: payload, withDestinationURL: moved)
		XCTAssertEqual(refusal(), .helperAbsent)
	}

	/// The driver log and the field check read these words.
	func testEachRefusalKeepsItsWord() {
		XCTAssertEqual(
			[Helper.Refusal.manifestUnreadable, .unpinned, .accountUnavailable, .downloadAbsent, .receiptMismatch,
			 .helperAbsent].map(\.rawValue),
			["manifest_unreadable", "unpinned", "account_unavailable", "download_absent", "receipt_mismatch",
			 "helper_absent"].map { "artifact_" + $0 })
	}

	func testEveryFieldOfTheRuntimePinIsRequired() throws {
		let complete: [String: Any] = ["version": "1.0", "file_name": "a", "source_url": "b", "sha256": digest, "size": 1]
		let read = { (runtime: [String: Any]) in
			Helper.pin(manifest: try JSONSerialization.data(withJSONObject: ["runtime": runtime]))
		}
		XCTAssertEqual(try read(complete).get(), .init(version: "1.0", sha256: digest))
		for key in complete.keys {
			for value in [nil, NSNull()] as [Any?] {
				var partial = complete
				partial[key] = value
				XCTAssertThrowsError(try read(partial).get(), key) { XCTAssertEqual($0 as? Helper.Refusal, .unpinned) }
			}
		}
	}

	func testTheDriverPackageIsRefusedForAnyFieldThatIsNotItsOwn() throws {
		let pin: [String: Any] = ["version": "6.0", "file_name": "driver.pkg", "sha256": digest,
			"team_identifier": "TEAM123456"]
		let package = home.appendingPathComponent(Helper.artifactHomeRelative + "/VirtualHIDDevice/6.0/driver.pkg")
		try FileManager.default.createDirectory(at: package.deletingLastPathComponent(), withIntermediateDirectories: true)
		// Every changed field below names a file that exists, so only its own rule refuses it.
		for name in ["driver.pkg", "driver.zip", "a b.pkg"] {
			try Data("p".utf8).write(to: package.deletingLastPathComponent().appendingPathComponent(name))
		}
		let read = { (changes: [String: Any]) in
			Helper.driverPackage(manifest: try JSONSerialization.data(
				withJSONObject: ["virtual_hid_device": pin.merging(changes) { $1 }]), home: self.home.path)
		}
		XCTAssertEqual(try read([:]), .init(path: package.path, sha256: digest, team: "TEAM123456"))
		for changes in [["version": "../VirtualHIDDevice/6.0"], ["file_name": "driver.zip"], ["file_name": "a b.pkg"],
						["sha256": digest.uppercased()], ["team_identifier": "TEAM12345"],
						["team_identifier": "TEAM1234567"], ["team_identifier": "TEAM12345'"]] {
			XCTAssertNil(try read(changes), "\(changes)")
		}
		try FileManager.default.removeItem(at: package)
		try FileManager.default.createSymbolicLink(atPath: package.path, withDestinationPath: "driver.zip")
		XCTAssertNil(try read([:]), "a link is not the package")
	}

	// MARK: - The publisher's refusal token

	func testARefusalDetailIsClosedAndBounded() {
		XCTAssertEqual(OwnedRuntimePublisherRefusal.closedDetail("aZ9_-| é/"), "aZ9_-----")
		let whole = String(repeating: "x", count: 120)
		XCTAssertEqual(OwnedRuntimePublisherRefusal.closedDetail(whole), whole)
		XCTAssertEqual(OwnedRuntimePublisherRefusal.closedDetail(whole + "y"), whole)
	}
}
