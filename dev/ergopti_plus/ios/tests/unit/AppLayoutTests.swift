// apps/ergoptia/src/ios/tests/unit/AppLayoutTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// A layout of the library as the keyboard reads it, on the cases Android and the shared core replay.
final class AppLayoutTests: XCTestCase {
	private typealias Case = [String: Any]

	private static func text(_ value: Any?) -> String? { value as? String }

	func testEveryCase() throws {
		let url = Fixtures.corpus.appendingPathComponent("layouts/app_layout_vectors.json")
		let file = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? Case)
		let layout = try Layout(
			id: "vectors", json: JSONSerialization.data(withJSONObject: try XCTUnwrap(file["layout"])))
		var seen = 0
		for c in try XCTUnwrap(file["values"] as? [Case]) {
			let code = try XCTUnwrap(c["code"] as? String)
			let level = Layout.Level(rawValue: try XCTUnwrap(c["level"] as? Int))
			XCTAssertEqual(layout.value(code, level), Self.text(c["expected"]), "value \(c)")
			seen += 1
		}
		for c in try XCTUnwrap(file["drawn"] as? [Case]) {
			XCTAssertEqual(layout.drawn(Self.text(c["value"])), c["expected"] as? String, "drawn \(c)")
			seen += 1
		}
		for c in try XCTUnwrap(file["combined"] as? [Case]) {
			let combined = layout.combined(try XCTUnwrap(c["value"] as? String), after: try XCTUnwrap(c["dead"] as? String))
			XCTAssertEqual(combined, c["expected"] as? String, "combined \(c)")
			seen += 1
		}
		for c in try XCTUnwrap(file["after"] as? [Case]) {
			XCTAssertEqual(layout.value(Self.text(c["value"]), after: Self.text(c["dead"])), Self.text(c["expected"]), "after \(c)")
			seen += 1
		}
		for c in try XCTUnwrap(file["layers"] as? [Case]) {
			XCTAssertEqual(layout.opensLayer(try XCTUnwrap(c["dead"] as? String)), c["expected"] as? Bool, "layer \(c)")
			seen += 1
		}
		for c in try XCTUnwrap(file["wanted"] as? [Case]) {
			XCTAssertEqual(layout.isWanted(try XCTUnwrap(c["code"] as? String)), c["expected"] as? Bool, "wanted \(c)")
			seen += 1
		}
		XCTAssertEqual(layout.hasAltgr, file["has_altgr"] as? Bool)
		XCTAssertGreaterThan(seen, 40, "the corpus holds cases")
	}
}
