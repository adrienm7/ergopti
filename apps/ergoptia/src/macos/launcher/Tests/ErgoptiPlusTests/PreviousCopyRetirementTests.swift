// Tests/ErgoptiPlusTests/PreviousCopyRetirementTests.swift

// ==============================================================================
// MODULE: Previous Copy Retirement Tests
// DESCRIPTION:
// Replays what a published swap left behind on real folders: an older copy of
// this app goes to the Trash, and a foreign, newer, unsigned or linked one, or
// one a running swap still owns, stays exactly where it is.
// ==============================================================================

import XCTest
@testable import ErgoptiPlus

final class PreviousCopyRetirementTests: XCTestCase {
	private var folder: URL!
	private let certificate = Data([1, 2, 3])

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("previous-copy-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
	}

	override func tearDownWithError() throws {
		try FileManager.default.removeItem(at: folder)
	}

	private var app: String { folder.appendingPathComponent(Identifiers.App.bundle).path }

	private func previous(_ bundle: String) -> String {
		folder.appendingPathComponent(bundle + PreviousCopyRetirement.suffix).path
	}

	private func writeCopy(at path: String, identifier: String, version: String) throws {
		let contents = URL(fileURLWithPath: path).appendingPathComponent("Contents")
		try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
		let info: [String: Any] = ["CFBundleIdentifier": identifier, "CFBundleVersion": version]
		try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
			.write(to: contents.appendingPathComponent("Info.plist"))
	}

	/// Runs the retirement with the running build 100 and records what it asked for.
	private func retire(environment: [String: String] = [:], leaf: Data? = Data([1, 2, 3]),
		signer: Data = Data([1, 2, 3]), failure: String? = nil) -> (moved: [String], asked: [String], log: [String]) {
		var asked: [String] = [], log: [String] = []
		let moved = PreviousCopyRetirement.retireOlderCopies(bundlePath: app, bundleVersion: "100",
			environment: environment, leaf: { leaf }, signed: { _, wanted in wanted == signer },
			trash: { asked.append($0); return failure }, log: { log.append($0) })
		return (moved, asked, log)
	}

	func testOlderCopiesOfBothNamesGoToTheTrash() throws {
		let current = previous(Identifiers.App.bundle), former = previous(Identifiers.MacosFormer.bundle)
		try writeCopy(at: current, identifier: kErgoptiBundleId, version: "99.10")
		try writeCopy(at: former, identifier: Identifiers.MacosFormer.launcherBundleId, version: "9")
		XCTAssertEqual(retire().moved, [current, former])
	}

	func testNothingBesideTheAppIsSilent() {
		let result = retire()
		XCTAssertEqual(result.asked, [])
		XCTAssertEqual(result.log, [])
	}

	func testAForeignAppStays() throws {
		try writeCopy(at: previous(Identifiers.App.bundle), identifier: "org.example.other", version: "1")
		let result = retire()
		XCTAssertEqual(result.asked, [])
		XCTAssertTrue(result.log.contains { $0.contains("not a copy of this app") })
	}

	func testASameOrNewerBuildStays() throws {
		for version in ["100", "101", "100.1"] {
			try writeCopy(at: previous(Identifiers.App.bundle), identifier: kErgoptiBundleId, version: version)
			XCTAssertEqual(retire().asked, [], version)
		}
	}

	func testACopySignedByAnotherCertificateStays() throws {
		try writeCopy(at: previous(Identifiers.App.bundle), identifier: kErgoptiBundleId, version: "1")
		XCTAssertEqual(retire(signer: Data([9])).asked, [])
	}

	func testAnAppWithoutACertificateRetiresNothing() throws {
		try writeCopy(at: previous(Identifiers.App.bundle), identifier: kErgoptiBundleId, version: "1")
		XCTAssertEqual(retire(leaf: nil).asked, [])
	}

	func testALinkToACopyStays() throws {
		let elsewhere = folder.appendingPathComponent("elsewhere").path
		try writeCopy(at: elsewhere, identifier: kErgoptiBundleId, version: "1")
		try FileManager.default.createSymbolicLink(atPath: previous(Identifiers.App.bundle),
			withDestinationPath: elsewhere)
		let result = retire()
		XCTAssertEqual(result.asked, [])
		XCTAssertTrue(result.log.contains { $0.contains("not a folder") })
	}

	func testARunningSwapKeepsItsPreviousApp() throws {
		try writeCopy(at: previous(Identifiers.App.bundle), identifier: kErgoptiBundleId, version: "1")
		XCTAssertEqual(retire(environment: [PreviousCopyRetirement.swapEnvironment: "/tmp/swap/ready"]).asked, [])
	}

	func testARefusedMoveIsLoggedAndNotCounted() throws {
		try writeCopy(at: previous(Identifiers.App.bundle), identifier: kErgoptiBundleId, version: "1")
		let result = retire(failure: "denied")
		XCTAssertEqual(result.moved, [])
		XCTAssertTrue(result.log.contains { $0.hasPrefix("ERROR:") && $0.contains("denied") })
	}

	func testATranslocatedAppLooksNowhere() {
		XCTAssertEqual(PreviousCopyRetirement.candidates(
			bundlePath: "/private/var/folders/x/AppTranslocation/y/d/" + Identifiers.App.bundle), [])
	}

	/// An unsigned folder never passes the real signature check.
	func testTheRealSignatureCheckRefusesAnUnsignedCopy() throws {
		let copy = previous(Identifiers.App.bundle)
		try writeCopy(at: copy, identifier: kErgoptiBundleId, version: "1")
		XCTAssertFalse(PreviousCopyRetirement.isSigned(copy, by: certificate))
	}
}
