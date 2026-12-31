// apps/ergoptia/src/ios/tests/unit/OfferedTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// How the bar offers what was copied last, on both phones alike (offered.cases.json, which says how a case reads).
final class OfferedTests: XCTestCase {
	private struct Case: Decodable {
		let age: Double
		let keeps: Int
		let closed, sensitive, begun, empty: Bool?
		let shown: String
	}
	private struct Cases: Decodable { let cases: [Case] }

	private func clips(_ all: [Clips.Clip], keeps: Int = 10) throws -> Clips {
		var settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		settings["offerMinutes"] = .number(keeps)
		settings["clipSensitive"] = .number(60)
		return try Clips(all, limits: .init(settings), rules: ClipRules(json: Data(Fixtures.text("clipboard.json").utf8)), now: 0)
	}

	func testTheSharedCases() throws {
		let file = try Data(contentsOf: Fixtures.out.appendingPathComponent("cases/offered.cases.json"))
		let cases = try JSONDecoder().decode(Cases.self, from: file).cases
		XCTAssertGreaterThan(cases.count, 10)
		for one in cases {
			var clips = try clips([Clips.Clip(text: "un", at: -one.age * 60, isSensitive: one.sensitive)], keeps: one.keeps)
			if one.closed == true { clips.use() }
			let form = clips.form(0, isBegun: one.begun ?? false, isEmpty: one.empty ?? true)
			XCTAssertEqual(form.rawValue, one.shown, "\(one)")
		}
	}

	/// Whole it has its cross; small it is a drawing alone; and one that was removed offers no older one.
	func testItsForms() throws {
		var clips = try clips([Clips.Clip(text: "deux", at: -1), Clips.Clip(text: "un", at: -2)])
		func offers(_ form: Clips.Form) -> [Tip] {
			clips.offers(0, hasParts: true, cleans: false, hasSensitive: true, masks: true, form: form)
		}
		XCTAssertEqual(offers(.full).map(\.kind), [.copied("deux"), .refuse])
		XCTAssertEqual(offers(.full).map(\.isSmall), [false, true])
		XCTAssertEqual(offers(.small).map(\.isSmall), [true])
		let word = Tip(label: "mot", kind: .word, removed: "")
		XCTAssertEqual(Tip.ordered(offers(.full) + [word]).map(\.kind), [.copied("deux"), .word, .refuse], "the words push it nowhere")
		XCTAssertTrue(offers(.none).isEmpty)
		clips.remove("deux")
		XCTAssertTrue(offers(.full).isEmpty)
		clips.add(Clips.Picture(file: "a.png", type: "public.png", bytes: 1), now: 3)
		XCTAssertNil(clips.fresh(4), "a picture is not written, and takes the place of the text before it")
	}

	func testTheFieldTellsWhetherTypingBegan() throws {
		let field = Field()
		let model = try Fixtures.model(field, Fixtures.words())
		model.start(.text)
		XCTAssertFalse(model.typist.isBegun)
		model.take(Tip(label: "un", kind: .copied("un"), removed: ""))
		XCTAssertTrue(model.typist.isBegun)
		model.start(.text)
		XCTAssertFalse(model.typist.isBegun)
	}
}
