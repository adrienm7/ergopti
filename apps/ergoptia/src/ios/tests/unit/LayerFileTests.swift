// apps/ergoptia/src/ios/tests/unit/LayerFileTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The layer files of the computers, by the cases that their loaders and Android replay (LayerFileTest.java).
final class LayerFileTests: XCTestCase {
	private struct Cases: Decodable {
		struct Expected: Decodable {
			let errors: [String]
			let layers: [String: [String: String]]
		}
		struct Vector: Decodable {
			let id, os: String
			let toml, file: String?
			let expected: Expected
		}
		let vectors: [Vector]
	}

	func testTheCasesOfEveryLoader() throws {
		let words = try LayerVocabulary(json: Data(Fixtures.text("layer_vocabulary.json").utf8))
		let folder = Fixtures.corpus.appendingPathComponent("keymap_layers")
		let cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: folder.appendingPathComponent("vectors.json")))
		XCTAssertGreaterThanOrEqual(cases.vectors.count, 25)
		for item in cases.vectors {
			// The only file the cases name is the layer the keyboard ships.
			let text = try item.file.map { _ in try Fixtures.text("layers/ergopti.toml") }
			let read = LayerFile(text ?? item.toml, platform: item.os, words: words)
			XCTAssertEqual(read.errors.sorted(), item.expected.errors.sorted(), item.id)
			XCTAssertEqual(read.layers.mapValues { $0.mapValues(\.form) }, item.expected.layers, item.id)
		}
	}

	/// A layout that carries its own layer holds the same tables, as an object.
	func testTheTablesOfALayout() throws {
		let words = try LayerVocabulary(json: Data(Fixtures.text("layer_vocabulary.json").utf8))
		let json = #"{"_meta":{"schema_version":1},"layers":{"own":{"all":{"KeyA":"arrow_left","KeyB":7,"KeyC":[1]},"linux":{"KeyA":"word_prev"}}}}"#
		let read = try LayerFile(json: Data(json.utf8), platform: "linux", words: words)
		XCTAssertEqual(read.layers["own"]?.mapValues(\.form), ["KeyA": "keystroke:ctrl+ArrowLeft@repeat"])
		XCTAssertEqual(read.layers["own"]?["KeyA"]?.action, "word_prev")
		XCTAssertEqual(read.errors.sorted(), ["invalid_value_type|own|all|KeyB|", "invalid_value_type|own|all|KeyC|"])
	}
}
