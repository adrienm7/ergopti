// apps/ergoptia/src/ios/tests/unit/LayoutListTests.swift

import XCTest

@testable import KeyboardCore

/// The list of layouts: what a search, a filter and an order leave of it, and in which order.
final class LayoutListTests: XCTestCase {
	private static let items = [
		("a", "Zeta", "fr", "Ergo"), ("b", "Alpha", "fr", ""), ("c", "Été", "en", ""), ("d", "Beta", "de", "Zeta")
	].map { LayoutItem(id: $0.0, name: $0.1, language: $0.2, source: $0.3) }
	/// The layout d was not measured, and b lacks signs of English.
	private static let scores = """
		a\tfr\t-20\t2\t1\t8\t40\t10\t0
		a\ten\t-40\t2\t1\t8\t40\t10\t0
		b\tfr\t-10\t3\t1\t8\t50\t10\t0
		b\ten\t-90\t1\t1\t8\t50\t10\t5
		c\tfr\t-60\t1\t1\t8\t30\t10\t0
		c\ten\t-5.5\t1\t1\t8\t30\t10\t0.1
		"""

	private func list(recent: [String] = ["c"]) throws -> LayoutList {
		LayoutList(LayoutListTests.items, scores: try LayoutScores(tsv: LayoutListTests.scores), recent: recent, language: "fr")
	}

	private func found(_ search: String = "", _ filter: LayoutList.Filter = .all, _ order: LayoutList.Order = .recent) throws -> String {
		try list().found(search, filter, order).map(\.id).joined()
	}

	func testTheLastUsedComesFirstThenTheLanguageOfThePhone() throws {
		XCTAssertEqual(try found(), "cbad")
		XCTAssertEqual(try list(recent: ["d", "a"]).found("", .all, .recent).map(\.id), ["d", "a", "b", "c"])
	}

	func testASearchIsANameFirst() throws {
		XCTAssertEqual(try found("ete"), "c", "accents and capitals say nothing")
		XCTAssertEqual(try found(" ZETA "), "ad", "a source comes after a name")
		XCTAssertEqual(try found("nothing"), "")
	}

	func testAFilterKeepsALanguage() throws {
		XCTAssertEqual(try found("", .french), "ba")
		XCTAssertEqual(try found("", .english), "c")
		XCTAssertEqual(try found("", .both), "ca", "neither the one that lacks signs, nor the one nobody measured")
	}

	func testAnOrderPutsTheBestFirstAndTheUnmeasuredLast() throws {
		XCTAssertEqual(try found("", .all, .name), "bdca")
		XCTAssertEqual(try found("", .all, .measure(.total)), "acbd", "the mean of both languages")
		XCTAssertEqual(try found("", .french, .measure(.total)), "ba", "the measures of the language kept")
		XCTAssertEqual(try found("", .all, .measure(.sameFinger)), "cbad", "less is better, and equals keep their order")
		XCTAssertEqual(try found("", .all, .measure(.alternation)), "bacd")
	}

	func testAFigureIsWrittenInFrench() throws {
		let scores = try LayoutScores(tsv: LayoutListTests.scores)
		XCTAssertEqual(scores.figure("c", .sameFinger, in: "en"), "1,0\u{202F}%")
		XCTAssertEqual(scores.figure("a", .total, in: nil), "-30")
		XCTAssertEqual(scores.figure("d", .total, in: nil), "non mesurée")
		XCTAssertThrowsError(try LayoutScores(tsv: "a\tfr\t1"))
	}

	/// The files the app carries, then the whole library once it came: the usual one is measured in both.
	func testTheRealListsAreRead() throws {
		try checkReal(index: Fixtures.text("index.json"), scores: Fixtures.text("scores.tsv"))
		func part(_ name: String) throws -> String { try String(contentsOf: Fixtures.part("layouts.all", name), encoding: .utf8) }
		try checkReal(index: part("index"), scores: part("scores"))
	}

	private func checkReal(index: String, scores: String) throws {
		let items = try JSONDecoder().decode([[String]].self, from: Data(index.utf8)).map {
			LayoutItem(id: $0[0], name: $0[1], language: $0[2], source: $0[3])
		}
		let list = LayoutList(items, scores: try LayoutScores(tsv: scores), recent: ["ergopti"], language: "fr")
		XCTAssertEqual(list.found("", .all, .recent).count, items.count)
		XCTAssertEqual(list.found("", .all, .recent).first?.id, "ergopti")
		let both = list.found("", .both, .measure(.total))
		XCTAssertTrue(both.contains { $0.id == "ergopti" })
		XCTAssertLessThan(both.count, items.count)
	}
}
