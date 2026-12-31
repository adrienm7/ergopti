// apps/ergoptia/src/ios/tests/unit/LayoutNamesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// What the page of layouts says of its filters, orders and measures.
final class LayoutNamesTests: XCTestCase {
	/// Two choices with one name could not be told apart on the screen.
	private func assertDistinct(_ texts: [String], line: UInt = #line) {
		XCTAssertEqual(Set(texts).count, texts.count, "\(texts)", line: line)
		XCTAssertFalse(texts.contains(""), line: line)
	}

	func testEachChoiceHasItsOwnWords() {
		assertDistinct(LayoutList.Filter.allCases.map(\.name))
		assertDistinct(LayoutList.Filter.allCases.compactMap(\.help))
		XCTAssertEqual(LayoutList.Filter.allCases.filter { $0.help == nil }, [.all], "it keeps everything")
		XCTAssertEqual(LayoutList.Order.all.count, 2 + LayoutScores.Measure.allCases.count)
		assertDistinct(LayoutList.Order.all.map(\.title))
		assertDistinct(LayoutList.Order.all.map(\.help))
	}

	/// The help says which end is the better one: the order must put that end first.
	func testTheHelpOfAMeasureTellsItsOrder() throws {
		let scores = try LayoutScores(tsv: "low\tfr\t1\t1\t1\t1\t1\t1\t0\nhigh\tfr\t2\t2\t2\t2\t2\t2\t0")
		let items = ["low", "high"].map { LayoutItem(id: $0, name: $0, language: "fr", source: "") }
		let list = LayoutList(items, scores: scores, recent: [], language: nil)
		for order in LayoutList.Order.all.dropFirst(2) {
			let isLowBetter = order.help.hasPrefix("Moins")
			XCTAssertEqual(list.found("", .all, order).map(\.id), isLowBetter ? ["low", "high"] : ["high", "low"], order.title)
		}
	}

	func testAMeasureHasItsUnit() throws {
		let scores = try LayoutScores(tsv: "a\tfr\t80.4\t1.25\t2\t1234.5\t30\t40\t0")
		func figure(_ measure: LayoutScores.Measure) -> String { scores.figure("a", measure, in: "fr") }
		XCTAssertEqual(figure(.total), "80")
		XCTAssertEqual(figure(.lateral), "2,0\u{202F}%")
		XCTAssertTrue(figure(.distance).hasSuffix("234,5\u{202F}mm"), figure(.distance))
		XCTAssertEqual(scores.figure("a", .total, in: "en"), "non mesurée")
		XCTAssertThrowsError(try LayoutScores(tsv: "a\tfr\t80"))
		XCTAssertThrowsError(try LayoutScores(tsv: "a\tfr\t80\t1\t2\tx\t30\t40\t0"))
	}

	/// Those that nobody measured come last, in the order they had.
	func testThoseWithoutAMeasureAreLast() throws {
		let scores = try LayoutScores(tsv: "m\tfr\t80\t1\t2\t3\t30\t40\t0")
		let items = ["c", "a", "m", "b"].map { LayoutItem(id: $0, name: $0, language: "fr", source: "") }
		let list = LayoutList(items, scores: scores, recent: ["c", "b"], language: "fr")
		XCTAssertEqual(list.found("", .all, .measure(.total)).map(\.id), ["m", "c", "b", "a"])
	}

	func testALanguageHasAName() {
		XCTAssertEqual(LayoutList.name(ofLanguage: "fr").prefix(1), "F")
		XCTAssertFalse(LayoutList.name(ofLanguage: "qzz").isEmpty, "a code nobody knows still says something")
	}
}
