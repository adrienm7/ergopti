// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/UpdateChannelFeedContractTests.swift

// ==============================================================================
// MODULE: Update Channel Feed Contract Tests
// DESCRIPTION:
// Pins the two names the feed shares with something outside this program: the
// defaults key an installed copy already wrote, and the Info.plist key the
// build stamps.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class UpdateChannelFeedContractTests: XCTestCase {
	private let stamped = "https://example.invalid/feeds/appcast-main.xml"

	/// A renamed key would forget the channel every installed copy subscribed to.
	func testTheChannelAnInstalledCopyStoredIsStillRead() throws {
		let suite = "UpdateChannelFeedContractTests." + UUID().uuidString
		let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
		defer { defaults.removePersistentDomain(forName: suite) }
		defaults.set("dev", forKey: "ErgoptiUpdateChannel")
		let feed = UpdateChannelFeed(defaults: defaults, bundleFeedURL: stamped, feeds: ["dev": "appcast-dev.xml"])
		XCTAssertEqual(feed.selectedFeedURLString(), "https://example.invalid/feeds/appcast-dev.xml")
	}

	func testTheFeedComesFromTheKeyTheBuildStamps() throws {
		let folder = FileManager.default.temporaryDirectory
			.appendingPathComponent("UpdateChannelFeedContractTests-" + UUID().uuidString + ".bundle")
		let contents = folder.appendingPathComponent("Contents")
		try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: folder) }
		let plist = try PropertyListSerialization.data(
			fromPropertyList: ["SUFeedURL": stamped], format: .xml, options: 0)
		try plist.write(to: contents.appendingPathComponent("Info.plist"))
		XCTAssertEqual(UpdateChannelFeed.stampedFeedURL(in: try XCTUnwrap(Bundle(url: folder))), stamped)
	}
}
