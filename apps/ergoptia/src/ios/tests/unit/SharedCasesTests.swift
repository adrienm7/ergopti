// apps/ergoptia/src/ios/tests/unit/SharedCasesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The cases that every phone keyboard answers (tests/android/unit of the touch-keyboard package).
final class SharedCasesTests: XCTestCase {
	private func cases(_ name: String) throws -> Data {
		try Data(contentsOf: Fixtures.out.appendingPathComponent("cases").appendingPathComponent("\(name).json"))
	}

	private func typist(_ field: Field, _ hotstrings: Hotstrings = Hotstrings(), wraps: Wraps = Wraps()) throws -> Typist {
		Typist(layout: try Fixtures.layout("ergopti"), hotstrings: hotstrings, words: nil, wraps: wraps, target: field)
	}

	private struct Space: Decodable {
		struct Case: Decodable {
			let name: String
			let enabled, french: Bool?
			let source, field, before, after, typed: String?
			let written: String?
			let steps: [[String]]
			private enum CodingKeys: CodingKey { case name, enabled, french, source, field, before, after, typed, written, steps }

			/// Whether « written » is there and null: no hotstring then.
			let isSilent: Bool

			init(from decoder: Decoder) throws {
				let box = try decoder.container(keyedBy: CodingKeys.self)
				func text(_ key: CodingKeys) throws -> String? { try box.decodeIfPresent(String.self, forKey: key) }
				name = try box.decode(String.self, forKey: .name)
				(enabled, french) = (try box.decodeIfPresent(Bool.self, forKey: .enabled), try box.decodeIfPresent(Bool.self, forKey: .french))
				(source, field, before) = (try text(.source), try text(.field), try text(.before))
				(after, typed, written) = (try text(.after), try text(.typed), try text(.written))
				steps = try box.decode([[String]].self, forKey: .steps)
				isSilent = box.contains(.written) && written == nil
			}
		}

		let vectors: [Case]
	}

	private func press(_ key: String, _ typist: Typist, _ field: Field, _ typed: String, _ written: String) {
		switch key {
		case "suggestion": typist.take(Tip(label: written, kind: .word, removed: typed))
		case "space": typist.type(" ")
		case "enter": typist.enter()
		case "backspace": typist.back()
		case "left", "right":
			field.move(key == "left" ? -1 : 1)
			typist.moved()
		default: typist.type(key)
		}
	}

	func testTheSpaceWrittenByItself() throws {
		let vectors = try JSONDecoder().decode(Space.self, from: cases("automatic_space_vectors")).vectors
		XCTAssertGreaterThan(vectors.count, 80)
		for vector in vectors {
			let field = Field()
			let hotstrings = Hotstrings()
			let (typed, written) = (vector.typed ?? "bjr", vector.written ?? "bonjour")
			let isStar = vector.source != "suggestion"
			if isStar, !vector.isSilent {
				hotstrings.add(typed + Hotstrings.magic, written, [.wordStart, .immediate], priority: Hotstrings.ownPriority)
			}
			let typist = try typist(field, hotstrings)
			(typist.options.hasSpaceAfterStar, typist.options.hasSpaceAfterTip) = isStar
				? (vector.enabled ?? true, true) : (true, vector.enabled ?? true)
			typist.options.writesFrench = vector.french ?? true
			typist.options.takesSpaces = (vector.field ?? "text") == "text"
			field.before = (vector.before ?? "") + typed
			field.after = vector.after ?? ""
			for step in vector.steps {
				press(step[0], typist, field, typed, written)
				XCTAssertEqual(field.before + "‸" + field.after, step[1], "\(vector.name), \(step[0])")
			}
		}
	}

	/// An app that writes there itself makes the space its own.
	func testATextChangedElsewhereKeepsItsSpace() throws {
		let field = Field()
		let hotstrings = Hotstrings()
		hotstrings.add("bjr★", "bonjour", [.wordStart, .immediate], priority: Hotstrings.ownPriority)
		let typist = try typist(field, hotstrings)
		field.before = "bjr"
		typist.type("★")
		XCTAssertEqual(field.before, "bonjour ")
		field.before = "autre "
		typist.type(",")
		XCTAssertEqual(field.before, "autre ,")
	}

	private struct Wrapped: Decodable {
		struct Case: Decodable {
			let typed, from: String
			let to: String?
			let on: [String]?
		}

		let cases: [Case]
	}

	/// The text is the one of Android; the selection is not kept, which iOS allows no keyboard.
	func testASignGoesAroundTheSelection() throws {
		let all = try JSONDecoder().decode(Wrapped.self, from: cases("wrap_vectors")).cases
		XCTAssertGreaterThan(all.count, 30)
		let wraps = try Wraps(json: Data(Fixtures.text("wraps.json").utf8))
		let settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		let usual = wraps.groups.filter { settings.flag("wrap_\($0)") }
		XCTAssertFalse(usual.isEmpty)
		for item in all {
			let parts = item.from.components(separatedBy: "¦")
			let field = Field()
			(field.before, field.selected, field.after) = (parts[0], parts[1], parts[2])
			let typist = try typist(field, wraps: wraps)
			typist.options.wraps = item.on.map(Set.init) ?? usual
			typist.type(item.typed)
			let expected = item.to?.replacingOccurrences(of: "¦", with: "") ?? parts[0] + item.typed + parts[2]
			XCTAssertEqual(field.before + field.after, expected, "\(item.typed) over \(item.from)")
		}
	}
}
