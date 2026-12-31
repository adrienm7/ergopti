// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ScreenVisionRefusalVectorsTests.swift

// ==============================================================================
// MODULE: Screen Vision Refusal Vectors Tests
// DESCRIPTION:
// Replays auto_click_refusal_vectors.json, the one list of what the picture
// search refuses and of what it passes over before it costs memory. The Lua,
// AutoHotkey and C# matchers replay the same list, so the systems answer alike.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class ScreenVisionRefusalVectorsTests: XCTestCase {
	private func vectors() throws -> [String: Any] {
		var url = URL(fileURLWithPath: #filePath)
		for _ in 0..<4 { url.deleteLastPathComponent() }
		url.appendPathComponent("../common/tests/corpus/keep_awake/auto_click_refusal_vectors.json")
		return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url.standardizedFileURL)) as? [String: Any])
	}
	/// The cases of one list; an empty one would prove nothing.
	private func cases(_ list: String, in all: [String: Any]) throws -> [(id: String, fields: [String: Any])] {
		let cases = try XCTUnwrap(all[list] as? [[String: Any]])
		XCTAssertFalse(cases.isEmpty, list)
		return try cases.map { (try XCTUnwrap($0["id"] as? String), $0) }
	}
	private func number(_ value: Any?) throws -> Double { try XCTUnwrap(value as? NSNumber).doubleValue }
	/// The options as the launcher reads them from a request: nil is its answer `invalid_request`.
	private func options(_ all: [String: Any], _ fields: [String: Any]) throws -> ScreenVisionMatchOptions? {
		let base = try XCTUnwrap(all["options"] as? [String: Any]), changes = try XCTUnwrap(fields["options"] as? [String: Any])
		return ScreenVisionMatchOptions(request: base.merging(changes) { $1 })
	}
	private func image(_ value: Any?) throws -> ScreenVisionGray {
		let rows = try XCTUnwrap(value as? [[Int]])
		return ScreenVisionGray(width: rows[0].count, height: rows.count, pixels: rows.flatMap { $0 })
	}

	func testEachRatioIsTheOneOfTheList() throws {
		for (id, fields) in try cases("ratio_vectors", in: vectors()) {
			let known = try XCTUnwrap(fields["known"] as? [NSNumber]).map(\.doubleValue)
			let ratio = ScreenVisionMatcher.ratio(capture: try number(fields["capture_scale"]), display: try number(fields["display_scale"]), known: known)
			XCTAssertEqual(ratio.map { [$0.p, $0.q] }, fields["expect"] as? [Int], id)
		}
	}

	func testEachRequestIsRefusedOrReadAsTheListSays() throws {
		let all = try vectors()
		for (id, fields) in try cases("option_vectors", in: all) {
			let reason = fields["reason"] as? String
			if let reason { XCTAssertEqual(reason, "invalid_request", id) }
			XCTAssertEqual(try options(all, fields) == nil, reason != nil, id)
		}
	}

	func testAFactorThatCannotFitIsPassedOver() throws {
		let all = try vectors(), screen = try image(all["image"]), template = try image(all["template"])
		for (id, fields) in try cases("size_vectors", in: all) {
			var read = try XCTUnwrap(try options(all, fields), id)
			let changes = try XCTUnwrap(fields["options"] as? [String: Any])
			read.captureScale = (changes["capture_scale"] as? NSNumber)?.doubleValue
			read.displayScale = (changes["display_scale"] as? NSNumber)?.doubleValue
			let hit = ScreenVisionMatcher.find(screen, template, read).hit
			let expected = try (fields["expect"] as? [String: Any]).map { place in try ["x", "y", "width", "height", "scale"].map { try number(place[$0]) } }
			XCTAssertEqual(hit.map { [Double($0.x), Double($0.y), Double($0.width), Double($0.height), $0.scale] }, expected, id)
		}
	}
}
