// apps/ergoptia/src/ios/tests/unit/HeldLayerTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// What the keys of a layer of the computers do on iOS, by the cases Android replays too (HeldLayerTest.java).
final class HeldLayerTests: XCTestCase {
	private struct Cases: Decodable {
		struct Case: Decodable {
			let name, layer, key, ios: String
			let selecting: Bool
		}
		let cases: [Case]
	}

	private func said(_ deed: HeldLayer.Deed?) -> String {
		switch deed {
		case nil: return "-"
		case .act(let action, let repeats): return (repeats ? "again:" : "do:") + action
		case .count(let times): return "count:\(times)"
		case .refused(let why, _): return "why:" + why
		}
	}

	func testTheSharedCases() throws {
		let words = try LayerVocabulary(json: Data(Fixtures.text("layer_vocabulary.json").utf8))
		let rules = try NavigationRules(json: Data(Fixtures.text("navigation.json").utf8))
		let data = try Data(contentsOf: Fixtures.out.appendingPathComponent("cases/layer_keys_vectors.json"))
		let all = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
		let own = try XCTUnwrap(all["layers"] as? [String: Any])
		var layers = ["advised": try HeldLayer(Fixtures.text("layers/\(rules.file).toml"), rules: rules, words: words)]
		for (name, tables) in own {
			let json = try JSONSerialization.data(withJSONObject: tables)
			layers[name] = HeldLayer(try LayerFile(json: json, platform: rules.reads, words: words), rules: rules, words: words)
		}
		let cases = try JSONDecoder().decode(Cases.self, from: data).cases
		XCTAssertGreaterThanOrEqual(cases.count, 28)
		for item in cases {
			let layer = try XCTUnwrap(layers[item.layer], item.layer)
			XCTAssertEqual(said(layer.deed(item.key, selecting: item.selecting)), item.ios, item.name)
		}
		for case .refused(let why, _)? in try XCTUnwrap(layers["advised"]).codes.map({ layers["advised"]?.deed($0) }) {
			XCTAssertNotNil(rules.says(why), why)
		}
		let none = HeldLayer(nil, rules: rules, words: words)
		XCTAssertNil(none.deed("KeyA"))
		XCTAssertEqual(none.says(rules.unknown), rules.says(rules.unknown))
		XCTAssertEqual(none.name(.act("an action to come", repeats: false)), "an action to come")
	}

	/// What a key of the layer does must be an action the keyboard knows: another one stops the extension.
	func testEveryActionIsKnown() throws {
		let words = try LayerVocabulary(json: Data(Fixtures.text("layer_vocabulary.json").utf8))
		let rules = try NavigationRules(json: Data(Fixtures.text("navigation.json").utf8))
		let layer = HeldLayer(try Fixtures.text("layers/\(rules.file).toml"), rules: rules, words: words)
		let model = try Fixtures.model(Field(), Fixtures.words())
		for code in layer.codes { if case .act(let action, _)? = layer.deed(code) { _ = model.act(action, time: 0) } }
	}
}
