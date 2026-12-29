// apps/ergoptia/src/ios/tests/unit/CuesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// What the keys and the bar say of the text, and the room left before Backspace.
final class CuesTests: XCTestCase {
	private func model(_ words: WordService? = nil, _ change: @escaping (inout Settings) -> Void) throws -> (KeyboardModel, Field) {
		let field = Field()
		return (try Fixtures.model(field, words ?? Fixtures.words(), change), field)
	}

	func testSpaceTellsTheLanguageOfTheSentence() throws {
		let (model, field) = try model(Fixtures.words(offered: ["fr", "en"])) { $0["languageCue"] = .flag(true) }
		XCTAssertNil(model.language, "nothing is written yet")
		field.before = "je suis dans la maison avec "
		XCTAssertEqual(model.language?.name, "Français")
		field.before = "the house is on the other side of "
		XCTAssertEqual(model.language?.name, "Anglais")
		let (off, text) = try self.model(Fixtures.words(offered: ["fr", "en"])) { _ in }
		text.before = field.before
		XCTAssertNil(off.language, "off until asked")
		let (one, other) = try self.model { $0["languageCue"] = .flag(true) }
		other.before = "je suis dans la maison avec "
		XCTAssertNil(one.language, "who writes one language knows it")
	}

	func testTheColorOfALanguageReadsOnTheKeys() throws {
		let catalog = try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))
		for theme in catalog.pages.flatMap(\.rows).first(where: { $0.id == "theme" })?.values ?? [] {
			var settings = try Settings(catalog)
			settings["theme"] = theme
			for isDark in [false, true] {
				let palette = Palette(settings, isDark: isDark, needsStrongEdge: false)
				for code in ["fr", "en"] { XCTAssertGreaterThanOrEqual(palette.color(of: Language(code: code)).contrast(with: palette.key), 7) }
			}
		}
	}

	func testEnterSaysWhatItDoesUnlessTheUserPrefersNot() throws {
		let (model, _) = try model { _ in }
		model.enter = .send
		XCTAssertEqual(model.enter.rawValue, "Envoyer")
		let (plain, _) = try self.model { $0["enterSign"] = .flag(false) }
		plain.enter = .send
		XCTAssertEqual(plain.enter, .line)
	}

	/// The room before Backspace belongs to no key; the key itself keeps the other half at least.
	func testTheRoomBeforeBackspaceDoesNothing() throws {
		let (usual, _) = try model { _ in }
		let (apart, _) = try model { $0["backGap"] = .number(50) }
		let was = try XCTUnwrap(usual.board.keys.first { $0.kind == .back })
		let back = try XCTUnwrap(apart.board.keys.first { $0.kind == .back })
		XCTAssertEqual(back.freed, 0.5, accuracy: 0.001)
		XCTAssertEqual(back.x + back.width, was.x + was.width, accuracy: 0.001)
		XCTAssertEqual(back.x - was.x, 0.5, accuracy: 0.001)
		XCTAssertNil(apart.key(atX: back.x - 0.1, y: back.y + 0.5, likely: ["e": 1]))
		XCTAssertEqual(usual.key(atX: back.x - 0.1, y: back.y + 0.5, likely: [:])?.kind, .back)
		XCTAssertEqual(apart.key(atX: back.x + 0.1, y: back.y + 0.5, likely: [:])?.kind, .back)
		XCTAssertNotEqual(apart.key(atX: back.x - 0.6, y: back.y + 0.5, likely: [:])?.kind, .back, "the key beside keeps its place")
	}

	func testTheOffersStandApartAsTheKeysUnlessAskedOtherwise() throws {
		var settings = try model { _ in }.0.settings
		(settings["space"], settings["lines"]) = (.number(3), .number(9))
		var choices = BarChoices(settings)
		XCTAssertEqual([choices.gap, choices.over], [3, 9])
		(settings["tipGapAsKeys"], settings["tipGap"]) = (.flag(false), .number(12))
		choices = BarChoices(settings)
		XCTAssertEqual([choices.gap, choices.over], [12, 12])
		XCTAssertFalse(choices.keepsArrow)
	}

	func testTheBarKnowsThatAWordIsBeingWritten() throws {
		let (model, field) = try model { _ in }
		XCTAssertFalse(model.typist.isWriting)
		field.before = "un mo"
		XCTAssertTrue(model.typist.isWriting)
		field.before = "un mot "
		XCTAssertFalse(model.typist.isWriting)
	}
}
