// apps/ergoptia/src/ios/tests/unit/NamesTests.swift

import XCTest

@testable import KeyboardCore

/// The names of the contacts, as words the keyboard knows and never writes down: the cases of NamesTest.java.
final class NamesTests: XCTestCase {
	private let field = Field()
	private let book = ["Zoélie Kervadec", "Zoélie O’Brannigan", "Zoéliane Martin-Kervadec", "Agent 007"]

	private func typist(_ words: WordService, _ names: [String]) throws -> Typist {
		let typist = Typist(
			layout: try Fixtures.layout("ergopti"), hotstrings: try Fixtures.hotstrings(Fixtures.usualFamilies()),
			spaces: try Fixtures.spaces(), rules: try Fixtures.rules(), words: words, target: field)
		typist.names = Names(names)
		return typist
	}

	private func offers(_ text: String, _ typist: Typist) -> [String] {
		field.before = text
		return typist.tips().map(\.label)
	}

	func testANameIsOfferedAndWritten() throws {
		let typist = try typist(Fixtures.words(), book)
		let offered = offers("Voici zoe", typist)
		// Two contacts bear it: it comes before the one that a single one has.
		let first = try XCTUnwrap(offered.firstIndex(of: "Zoélie"), "\(offered)")
		XCTAssertLessThan(first, try XCTUnwrap(offered.firstIndex(of: "Zoéliane")))
		typist.take(try XCTUnwrap(typist.tips().first { $0.label == "Zoélie" }))
		XCTAssertEqual(field.before, "Voici Zoélie ")
		XCTAssertEqual(offers("Voici Kerv", typist).first, "Kervadec", "after a capital, a name is what is meant")
	}

	func testANameIsNoMistakeAndIsNotLearned() throws {
		let words = try Fixtures.words()
		let typist = try typist(words, book)
		for text in ["Le Kervadec part ", "Voici O’Brannigan qui part ", "Avec d’Kervadec on part "] {
			for _ in 0..<3 {
				field.before = ""
				typist.startField()
				for c in text { typist.type(String(c)) }
				XCTAssertEqual(field.before, text)
			}
		}
		let learned = words.learned.lowercased()
		XCTAssertTrue(learned.contains("part"))
		for name in ["kervadec", "brannigan"] { XCTAssertFalse(learned.contains(name), learned) }
	}

	func testANameThatIsAWordIsNotOfferedTwice() throws {
		let names = ["Maison Zoulou", "Zouave Zouglou", "Zoubida Zoulaga", "Zoulema Zoumba"]
		let typist = try typist(Fixtures.words(), names)
		let rare = Set(["Zouglou", "Zoubida", "Zoulaga", "Zoulema", "Zoumba"])
		XCTAssertEqual(offers("Voici Zou", typist).filter(rare.contains).count, 2)
		XCTAssertLessThanOrEqual(offers("Voici Maiso", typist).filter { $0.lowercased() == "maison" }.count, 1)
		XCTAssertFalse(offers("Voici (", typist).contains { $0.hasPrefix("Zou") })
		typist.names = Names()
		XCTAssertTrue(offers("Voici Zou", typist).filter(rare.contains).isEmpty, "turned off, they are gone")
	}

	func testANameWithAnApostropheIsWhole() {
		XCTAssertTrue(Names(book).has("o'brannigan"))
		XCTAssertFalse(Names(book).has("007"))
		XCTAssertFalse(Names(book).has("zoeli"))
	}
}
