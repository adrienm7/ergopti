// apps/ergoptia/src/ios/tests/unit/EditBlockTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The block that edits a text: its places and its slides by the cases Android replays too (EditBlockTest.java), and how
/// its keys look on iOS.
final class EditBlockTests: XCTestCase {
	private func cases(_ name: String) throws -> [[String: Any]] {
		let data = try Data(contentsOf: Fixtures.out.appendingPathComponent("cases/edit_block_vectors.json"))
		let all = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
		return try XCTUnwrap(all[name] as? [[String: Any]])
	}

	private func book() throws -> LayerBook {
		let rules = try NavigationRules(json: Data(Fixtures.text("navigation.json").utf8))
		let words = try LayerVocabulary(json: Data(Fixtures.text("layer_vocabulary.json").utf8))
		let layer = HeldLayer(try Fixtures.text("layers/\(rules.file).toml"), rules: rules, words: words)
		return LayerBook(layer: layer, signs: try ActionSigns(json: Data(Fixtures.text("action_icons.json").utf8)))
	}

	func testTheSharedPlaces() throws {
		let all = try cases("cases")
		XCTAssertGreaterThanOrEqual(all.count, 15)
		for item in all {
			let name = try XCTUnwrap(item["name"] as? String)
			var settings = try Fixtures.settings()
			for (id, value) in try XCTUnwrap(item["settings"] as? [String: Any]) {
				switch id {
				case "mirror": settings["editMirror"] = .flag(true)
				case "style": settings["editStyle"] = .text(try XCTUnwrap(value as? String))
				case "look": settings["look"] = .text(try XCTUnwrap(value as? String))
				default: settings["editKey_" + id] = .text(try XCTUnwrap(value as? String))
				}
			}
			let block = EditBlock(settings, width: try XCTUnwrap(item["width"] as? Double), height: try XCTUnwrap(item["height"] as? Double))
			let keys = try XCTUnwrap(item["keys"] as? [String: [Any]])
			XCTAssertEqual(Set(block.places.map(\.id)), Set(keys.keys), name)
			for place in block.places {
				let said = try XCTUnwrap(keys[place.id])
				XCTAssertEqual([place.does, place.ground.rawValue], said.prefix(2).map { "\($0)" }, "\(name), \(place.id)")
				let box = [place.box.left, place.box.top, place.box.width, place.box.height]
				for (found, asked) in zip(box, said.dropFirst(2)) {
					XCTAssertEqual(found, try XCTUnwrap(asked as? Double), accuracy: 0.02, "\(name), \(place.id)")
				}
			}
			for tap in try XCTUnwrap(item["taps"] as? [[Any]]) {
				let (x, y) = (try XCTUnwrap(tap[0] as? Double), try XCTUnwrap(tap[1] as? Double))
				let place = block.place(at: x, y)
				XCTAssertEqual(place.map(\.id) ?? "", tap[2] as? String, "\(name) \(tap) \(block.places.map { "\($0.id) \($0.box)" })")
			}
		}
	}

	func testTheSharedSlides() throws {
		let all = try cases("slides")
		XCTAssertGreaterThanOrEqual(all.count, 7)
		for item in all {
			let name = try XCTUnwrap(item["name"] as? String)
			var pad = Trackpad(x: 0, y: 0, time: 0, isFar: try XCTUnwrap(item["far"] as? Bool))
			let moves = try XCTUnwrap(item["moves"] as? [[Double]])
			let does = try XCTUnwrap(item["does"] as? [String])
			for (move, asked) in zip(moves, does) {
				let said: String
				switch pad.slide(x: move[0], y: move[1], time: Int(move[2])) {
				case nil: said = ""
				case .letters(let count): said = "letters \(count)"
				case .lines(let count): said = "lines \(count)"
				}
				XCTAssertEqual(said, asked, name)
			}
		}
		var still = Trackpad(x: 0, y: 0, time: 5, isFar: true)
		XCTAssertEqual(still.slide(x: 23, y: 0, time: 5), .letters(2), "a clock that did not move hurries nothing")
	}

	/// The keys that would select are gray at their place, and say why; the others work.
	func testWhatIosRefusesIsGray() throws {
		let (settings, book) = (try Fixtures.settings(), try book())
		let palette = Palette(settings, isDark: true, needsStrongEdge: false)
		let block = EditBlock(settings, width: 390, height: 220)
		let selects = try XCTUnwrap(book.layer.says("selects"))
		func look(_ id: String, hasSelection: Bool = true, isPressed: Bool = false) throws -> EditKeyLook {
			let place = try XCTUnwrap(block.places.first { $0.id == id }, id)
			return EditKeyLook(place, block, palette, book, hasSelection: hasSelection, isPressed: isPressed)
		}
		for id in ["select", "top1", "top4"] { XCTAssertEqual(try look(id).why, selects, id) }
		XCTAssertEqual(try look("select").spoken, "Sélectionner. " + selects)
		XCTAssertEqual(try look("escape").why, book.layer.says("keys"))
		for id in ["pad4", "undo", "left3", "right3", "bottom3", "letters"] { XCTAssertNil(try look(id).why, id) }
		XCTAssertEqual(try look("pad4").deed, .act("left", repeats: true))
		XCTAssertNil(try look("letters").deed)
		XCTAssertEqual(try look("letters").text, "ABC")
		XCTAssertEqual(try look("letters").spoken, "Revenir aux lettres")
		XCTAssertEqual(try look("left1").text, "Couper")
		XCTAssertNil(try look("left1").why)
		XCTAssertEqual(try look("left1", hasSelection: false).why, BlockData.Texts.empty)
		XCTAssertEqual(try look("pad4", isPressed: true).fill, palette.pressed)
		XCTAssertEqual(try look("right3").fill, palette.dress(.enter).fill)
		for place in block.places {
			let key = try look(place.id)
			XCTAssertTrue(key.sign != nil || key.text?.isEmpty == false, place.id)
		}
	}

	/// Each place has its size of sign, an action without a sign of its own takes that of its move, and a finger between two
	/// keys finds the nearest one.
	func testASignForEachPlace() throws {
		var settings = try Fixtures.settings()
		let book = try book()
		settings["editKey_left1"] = .text(BlockData.selecting)
		settings["editKey_left2"] = .text("keyswide")
		let block = EditBlock(settings, width: 390, height: 220)
		let places = Dictionary(uniqueKeysWithValues: block.places.map { ($0.id, $0) })
		let sizes = [("pad4", BlockData.Signs.near), ("pad1", BlockData.Signs.far), ("top1", BlockData.Signs.strip), ("undo", BlockData.Signs.key)]
		for (id, size) in sizes { XCTAssertEqual(places[id]?.sign, size, id) }
		let palette = Palette(settings, isDark: true, needsStrongEdge: false)
		func look(_ id: String) throws -> EditKeyLook {
			EditKeyLook(try XCTUnwrap(places[id]), block, palette, book, hasSelection: true, isPressed: false)
		}
		XCTAssertNotNil(try look("left1").sign)
		XCTAssertNotNil(try look("left1").why)
		let wide = try look("left2")
		XCTAssertTrue(wide.sign != nil || wide.text?.isEmpty == false)
		let (left, pad) = (try XCTUnwrap(places["left2"]).box, try XCTUnwrap(places["pad4"]).box)
		let (from, to) = (left.left + left.width, pad.left)
		XCTAssertEqual(block.place(at: from + 1, left.middle.y)?.id, "left2")
		XCTAssertEqual(block.place(at: to - 1, left.middle.y)?.id, "pad4")
		XCTAssertEqual(block.place(at: (from + to) / 2 - 0.5, left.middle.y)?.id, "left2")
		XCTAssertNil(block.place(at: from + 1, -40))
	}

	/// Every key can be read, in every style and in both looks; the surface says where to slide.
	func testEveryStyleReads() throws {
		let (book, catalog) = (try book(), try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		let themes = try XCTUnwrap(catalog.pages.flatMap(\.rows).first { $0.id == "theme" }?.values)
		for theme in themes {
			for style in [""] + BlockData.Styles.id {
				for isDark in [true, false] {
					var settings = try Settings(catalog)
					settings["editStyle"] = .text(style)
					settings["theme"] = theme
					try read(settings, Palette(settings, isDark: isDark, needsStrongEdge: false), book, "\(theme) \(style) \(isDark)")
				}
			}
		}
	}

	private func read(_ settings: Settings, _ palette: Palette, _ book: LayerBook, _ name: String) throws {
		let block = EditBlock(settings, width: 390, height: 220)
		for place in block.places {
			let key = EditKeyLook(place, block, palette, book, hasSelection: true, isPressed: false)
			guard key.why == nil else { continue }
			let onPad = block.isOnPad(place.box.middle.x, place.box.middle.y) ? EditKeyLook.tone(block.padGround, palette) : nil
			let strip = place.role == .strip && !block.strips.isEmpty ? palette.special : nil
			let ground = key.fill ?? onPad ?? strip ?? palette.back
			XCTAssertGreaterThanOrEqual(key.ink.contrast(with: ground), key.sign == nil ? 6.99 : Palette.signContrast, "\(name) \(place.id)")
		}
		XCTAssertEqual(EditKeyLook.dots(block, palette).isEmpty, !block.slides, name)
	}

	func testBesideTheLettersOfAWideScreen() throws {
		var settings = try Fixtures.settings()
		XCTAssertEqual(EditBlock.beside(settings, width: 390), 0)
		XCTAssertEqual(EditBlock.beside(settings, width: 720), Double(BlockData.beside))
		XCTAssertFalse(EditBlock.isMirrored(settings))
		settings["editBeside"] = .flag(false)
		XCTAssertEqual(EditBlock.beside(settings, width: 720), 0)
	}

	func testTheButtonOpensIt() throws {
		let model = try Fixtures.model(Field(), nil)
		XCTAssertEqual(model.act("edit", time: 0), .edit)
		XCTAssertTrue(BarChoices(model.settings).buttons(isCuttable: false, hasEmojis: false, needsGlobe: false).contains(.edit))
	}
}
