// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/BundleCopyDecisionTests.swift

// ==============================================================================
// MODULE: Bundle Copy Decision Tests
// DESCRIPTION:
// What the launcher tells its log when it leaves, moves or refuses another copy
// of the app, and the names it shares with the Lua release swap.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class BundleCopyDecisionTests: XCTestCase {
	private typealias Record = FormerIdentityMigration.BundleRecord
	private var folder: URL!

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("bundle-copy-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
	}

	override func tearDownWithError() throws {
		try FileManager.default.removeItem(at: folder)
	}

	/// The macOS driver's folder, whose Lua the names below are shared with.
	private static let driver: URL = {
		var url = URL(fileURLWithPath: #filePath)
		for _ in 0..<4 { url.deleteLastPathComponent() }
		return url
	}()

	/// Runs the retirement beside an app of build 100 and returns its log.
	private func retirementLog(swap: Bool = false, signed: Bool = true, failure: String? = nil) -> [String] {
		var log: [String] = []
		PreviousCopyRetirement.retireOlderCopies(
			bundlePath: folder.appendingPathComponent(Identifiers.App.bundle).path, bundleVersion: "100",
			environment: swap ? ["ERGOPTI_UPDATER_BOOT_READY": "/ready"] : [:],
			leaf: { Data([1]) }, signed: { _, _ in signed }, trash: { _ in failure }, log: { log.append($0) })
		return log
	}

	/// Leaves the copy a release swap would, and returns its path.
	private func leaveCopy(version: String) throws -> String {
		let copy = folder.appendingPathComponent(Identifiers.App.bundle + ".previous")
		let contents = copy.appendingPathComponent("Contents")
		try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
		try PropertyListSerialization.data(
			fromPropertyList: ["CFBundleIdentifier": kErgoptiBundleId, "CFBundleVersion": version],
			format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
		return copy.path
	}

	func testARetirementSaysWhatItDidWithTheCopy() throws {
		let copy = try leaveCopy(version: "99")
		XCTAssertEqual(retirementLog(), ["previous copy retirement moved \(copy) to the Trash"])
		XCTAssertEqual(retirementLog(signed: false),
			["previous copy retirement left \(copy) alone: its signature is not this app's"])
		XCTAssertEqual(retirementLog(failure: "full"),
			["ERROR: previous copy retirement could not move \(copy) to the Trash: full"])
		XCTAssertEqual(retirementLog(swap: true),
			["previous copy retirement skipped: the swap that opened this start still owns the previous app"])
		_ = try leaveCopy(version: "100")
		XCTAssertEqual(retirementLog(),
			["previous copy retirement left \(copy) alone: its build is not older than this one"])
	}

	func testARunningSwapWithNoCopySaysNothing() {
		XCTAssertEqual(retirementLog(swap: true), [])
	}

	/// The Lua swap names the copy it keeps and the start it watches.
	func testTheReleaseSwapUsesTheSameNames() throws {
		let installer = try String(
			contentsOf: Self.driver.appendingPathComponent("updater/engine/release_installer.lua"), encoding: .utf8)
		XCTAssertTrue(installer.contains("app .. \"\(PreviousCopyRetirement.suffix)\""))
		XCTAssertTrue(installer.contains("--env \"\(PreviousCopyRetirement.swapEnvironment)="))
	}

	func testABlockedRenameNamesItsReason() {
		let former = "/Applications/" + Identifiers.MacosFormer.bundle
		let renamed = "/Applications/" + Identifiers.App.bundle
		let plan = { (path: String, held: Record?) in
			FormerIdentityMigration.bundlePlan(bundlePath: path, bundleIdentifier: kErgoptiBundleId,
				bundleVersion: "100", existing: { _ in held })
		}
		XCTAssertEqual(plan("/x/AppTranslocation/y/" + Identifiers.MacosFormer.bundle, nil),
			.blocked("the app runs from a translocated copy"))
		XCTAssertEqual(plan(former, Record(identifier: "org.example.other", version: "1")),
			.blocked("\(renamed) already exists and is not a copy of this app"))
	}

	/// The Lua Storage module reads every setting under its own prefix.
	func testTheNoticeKeysLiveInTheStorageNamespace() throws {
		let storage = try String(
			contentsOf: Self.driver.appendingPathComponent("core/fs/adapters/storage.lua"), encoding: .utf8)
		XCTAssertTrue(storage.contains("PHYSICAL_PREFIX = \"ergopti.\""))
		XCTAssertEqual(FormerIdentityMigration.noticeSettingKey,
			"ergopti." + Identifiers.MacosNotifications.formerIdentityNoticeSetting)
	}
}
