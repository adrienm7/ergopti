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

	/// What a layout holds may be of a kind no file has: it is refused, and not written when a key changes.
	func testWhatALayoutHoldsBeyondAFile() throws {
		let words = try LayerVocabulary(json: Data(Fixtures.text("layer_vocabulary.json").utf8))
		let json = #"{"_meta":{"schema_version":1,"more":[1]},"layers":{"nav":{"all":{"KeyA":"enter","KeyB":true,"KeyC":null}}}}"#
		let read = try LayerFile(json: Data(json.utf8), platform: "linux", words: words)
		XCTAssertEqual(read.layers["nav"]?.keys.sorted(), ["KeyA"])
		let written = read.changed("nav", [:], heading: [])
		XCTAssertEqual(written, "\n[_meta]\nschema_version = 1\n\n[layers.nav.all]\n\"KeyA\" = \"enter\"\n\"KeyB\" = true\n")
	}

	/// An action that one system does not have says so, with its reason.
	func testAnActionOfAnotherSystem() throws {
		let words = try LayerVocabulary(json: Data(Fixtures.text("layer_vocabulary.json").utf8))
		let action = try XCTUnwrap(words.actions.values.first { $0.does[words.place("linux")].isEmpty })
		let text = "[_meta]\nschema_version = 1\n[layers.nav.all]\nKeyA = \"\(action.id)\"\n"
		XCTAssertEqual(LayerFile(text, platform: "linux", words: words).errors, ["unavailable_on_os|nav|all|KeyA|\(action.reason)"])
	}

	func testTheNameOfALayer() {
		for name in ["nav", "a1_b"] { XCTAssertTrue(LayerFile.isName(name), name) }
		for name in ["", "1a", "a-b", "aB", "é"] { XCTAssertFalse(LayerFile.isName(name), name) }
	}

	private struct Written: Decodable {
		struct Case: Decodable {
			let name, text: String
			let keys: [String: String?]
			let gives: String?
		}
		let cases: [Case]
	}

	/// The layer editor of the computers and Android write the same file (test-layer-editor-model.cjs, LayerFileTest.java).
	func testTheFilesWritten() throws {
		let words = try LayerVocabulary(json: Data(Fixtures.text("layer_vocabulary.json").utf8))
		let rules = try NavigationRules(json: Data(Fixtures.text("navigation.json").utf8))
		let url = Fixtures.out.appendingPathComponent("cases/layer_write_vectors.json")
		let cases = try JSONDecoder().decode(Written.self, from: Data(contentsOf: url)).cases
		XCTAssertGreaterThanOrEqual(cases.count, 11)
		let head = rules.heading.map { "# \($0)\n" }.joined() + "\n"
		for item in cases {
			let file = LayerFile(item.text, platform: rules.reads, words: words)
			XCTAssertEqual(file.isWritable, item.gives != nil, item.name)
			let written = file.changed(rules.layer, item.keys, heading: rules.heading)
			XCTAssertEqual(written, item.gives.map { head + $0 }, item.name)
			let again = written.map { LayerFile($0, platform: rules.reads, words: words) }
			XCTAssertEqual(again?.changed(rules.layer, [:], heading: rules.heading), written, item.name)
		}
	}
}
