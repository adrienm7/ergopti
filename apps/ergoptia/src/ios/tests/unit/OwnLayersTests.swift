// apps/ergoptia/src/ios/tests/unit/OwnLayersTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The layers of the user: which one a layout opens, a key changed in a copy, and their way through a backup.
final class OwnLayersTests: XCTestCase {
	private var rules: NavigationRules!
	private var words: LayerVocabulary!
	private var settings: Settings!

	override func setUpWithError() throws {
		rules = try NavigationRules(json: Data(Fixtures.text("navigation.json").utf8))
		words = try LayerVocabulary(json: Data(Fixtures.text("layer_vocabulary.json").utf8))
		settings = try Fixtures.settings()
	}

	private func shipped(_ id: String) -> String? { try? Fixtures.text("layers/\(id).toml") }

	private func deed(_ code: String, in layout: String = "ergopti") -> HeldLayer.Deed? {
		HeldLayer(settings.layerFile(of: layout, rules, shipped: shipped), rules: rules, words: words).deed(code)
	}

	private func change(_ code: String, to action: String?, in layout: String = "ergopti") -> Bool {
		settings.change(layerKey: code, of: layout, to: action, rules, words, shipped: shipped)
	}

	func testWhichLayerALayoutOpens() {
		XCTAssertEqual(settings.layer(of: "bepo", rules), rules.file)
		settings.choose(layer: "own-2", for: Settings.everywhere)
		XCTAssertEqual(settings.layer(of: "bepo", rules), "own-2")
		XCTAssertEqual(deed("KeyK", in: "bepo"), .act("left", repeats: true), "one that is gone gives the one Ergopti ships")
		settings.choose(layer: Settings.noLayer, for: "bepo")
		XCTAssertEqual(settings.layer(of: "bepo", rules), Settings.noLayer)
		XCTAssertEqual(settings.layer(of: "ergopti", rules), "own-2")
		XCTAssertNil(deed("KeyK", in: "bepo"))
		settings.choose(layer: Settings.layoutLayer, for: "bepo")
		XCTAssertEqual(settings.layer(of: "bepo", rules), rules.file)
		settings.choose(layer: "of-a-later-version", for: "bepo")
		XCTAssertEqual(deed("KeyK", in: "bepo"), .act("left", repeats: true))
		settings.choose(layer: nil, for: "bepo")
		settings.choose(layer: nil, for: Settings.everywhere)
		XCTAssertNil(settings.saved.layers)
	}

	func testAKeyIsChangedInACopy() {
		XCTAssertTrue(change("KeyK", to: "copy"))
		XCTAssertEqual(settings.layer(of: "ergopti", rules), "own-1")
		XCTAssertEqual(settings.layer(of: "bepo", rules), rules.file, "the others keep theirs")
		XCTAssertEqual(deed("KeyK"), .act("copy", repeats: false))
		XCTAssertEqual(deed("KeyL"), .act("right", repeats: true))
		XCTAssertTrue(change("KeyL", to: "clips"))
		XCTAssertEqual(settings.ownLayers.count, 1, "the copy is changed in its turn")
		XCTAssertEqual(deed("KeyL"), .act("clips", repeats: false))
		XCTAssertTrue(change("KeyL", to: nil))
		XCTAssertNil(deed("KeyL"))
		XCTAssertTrue(change("KeyK", to: "undo", in: "bepo"))
		XCTAssertEqual(settings.layer(of: "bepo", rules), "own-2")
		XCTAssertEqual(deed("KeyK"), .act("copy", repeats: false))
	}

	func testAFileThatCannotBeReadIsLeftAsItIs() {
		settings.ownLayers = ["own-1": "[layers"]
		settings.choose(layer: "own-1", for: "ergopti")
		XCTAssertFalse(change("KeyK", to: "copy"))
		XCTAssertEqual(settings.ownLayers, ["own-1": "[layers"])
	}

	func testABackupCarriesThem() throws {
		XCTAssertTrue(change("KeyK", to: "copy"))
		settings.choose(layer: Settings.noLayer, for: Settings.everywhere)
		let file = try Backup.write(settings, layouts: [:])
		let texts = try XCTUnwrap((JSONSerialization.jsonObject(with: file) as? [String: Any])?["texts"] as? [String: String])
		XCTAssertEqual([texts["layer"], texts["layer_ergopti"]], ["none", "own-1"])
		func read(_ file: Data) throws -> Settings {
			try Backup(file, usual: Fixtures.settings()) { _ in true } reads: { LayerFile($0, platform: self.rules.reads, words: self.words).isWritable }
				.settings
		}
		let back = try read(file)
		XCTAssertEqual(back.ownLayers, settings.ownLayers)
		XCTAssertEqual(back.saved.layers, settings.saved.layers)
		settings.replace(by: back)
		XCTAssertEqual(deed("KeyK"), .act("copy", repeats: false))
		for wrong in [["../x": ""], ["own-1": "[layers"]] {
			var broken = settings!
			broken.ownLayers = wrong
			XCTAssertThrowsError(try read(Backup.write(broken, layouts: [:])))
		}
	}
}
