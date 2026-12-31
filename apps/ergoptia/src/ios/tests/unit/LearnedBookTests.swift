// apps/ergoptia/src/ios/tests/unit/LearnedBookTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// What the pages of the learned words and addresses say, and what they ask of the keyboard.
final class LearnedBookTests: XCTestCase {
	private let written = Date(timeIntervalSince1970: 1000)
	private var before: Date { written - 10 }
	private var after: Date { written + 10 }

	private func word(_ word: String, _ times: Int, last: Int = 1) -> LearnedWord { LearnedWord(word: word, times: times, last: last, day: nil, isKept: false) }

	private func catalog() throws -> SettingsCatalog { try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)) }

	private func rules() throws -> LearnedRules { try LearnedRules(charset: Fixtures.text("words/charset.txt"), rules: Fixtures.text("words/context.toml")) }

	private func book(_ wishes: [String: Wish] = [:], isDamaged: Bool = false, _ change: (inout Settings) -> Void = { _ in }) throws -> LearnedBook {
		let known = LearnedBook.Known(
			words: [word("zorblax", 3), word("ergoptix", 1)], banned: ["vieux"], addresses: ["zoé@exemple.fr", "a@b.fr"], isDamaged: isDamaged)
		var settings = try Fixtures.settings()
		change(&settings)
		return LearnedBook((known, written), wishes, settings, try catalog())
	}

	// ======= What is shown =======

	func testWithoutFullAccessNothingIsKnown() throws {
		let book = LearnedBook(nil, ["nouvix": Wish(.known(times: 5, isKept: true), date: after)], try Fixtures.settings(), try catalog())
		XCTAssertFalse(book.isTold)
		XCTAssertFalse(book.isDamaged)
		XCTAssertEqual([book.wordCount, book.addressCount], ["", ""])
		XCTAssertEqual(book.list.words.map(\.word), ["nouvix"], "what was asked is shown all the same")
		XCTAssertEqual(book.addresses(with: "").notice, "iOS ne laisse le clavier donner cette liste à l’application qu’avec l’accès complet.")
	}

	func testTheWordsAndWhatWasAskedSince() throws {
		let book = try book(["zorblax": Wish(.forgotten, date: after), "ergoptix": Wish(.forgotten, date: before)], isDamaged: true)
		XCTAssertTrue(book.isTold)
		XCTAssertTrue(book.isDamaged)
		XCTAssertEqual(book.list.words.map(\.word), ["ergoptix"], "the older wish is done")
		XCTAssertEqual(book.list.banned, ["vieux"])
		XCTAssertEqual([book.wordCount, book.addressCount], ["1", "2"])
	}

	/// The keyboard forgets when it opens: the page is empty as soon as it is asked.
	func testAllIsForgottenAtOnce() throws {
		let words = try book { $0.forgotten = self.after }
		XCTAssertTrue(words.list.words.isEmpty)
		XCTAssertTrue(words.list.banned.isEmpty)
		XCTAssertEqual(words.addressCount, "2", "the addresses are forgotten apart")
		XCTAssertEqual(try book { $0.forgotten = self.before }.wordCount, "2", "already done")
		let addresses = try book { $0.forgottenAddresses = self.after }
		XCTAssertEqual([addresses.wordCount, addresses.addressCount], ["2", "0"])
		XCTAssertEqual(try book { $0.forgottenAddresses = self.before }.addressCount, "2")
	}

	func testHowManyWereFound() {
		XCTAssertEqual(LearnedBook.said(0, asked: " "), "Aucun mot appris pour l’instant.")
		XCTAssertEqual(LearnedBook.said(0, asked: " zz "), "Aucun mot appris ne contient « zz ».")
		XCTAssertEqual(LearnedBook.said(1, asked: ""), "1 mot")
		XCTAssertEqual(LearnedBook.said(12, asked: "a"), "12 mots")
	}

	func testTheAddressesAreFoundByAFewLetters() throws {
		let book = try book(["a@b.fr": Wish(.forgotten, date: after), "zoé@exemple.fr": Wish(.forgotten, date: before)])
		XCTAssertEqual(book.addresses(with: "").found, ["zoé@exemple.fr"], "one is asked away, the other was typed again since")
		XCTAssertNil(book.addresses(with: "").notice)
		XCTAssertEqual(book.addresses(with: "ZOE@ex").found, ["zoé@exemple.fr"])
		XCTAssertEqual(book.addresses(with: "zz").notice, "Rien ne correspond.")
		XCTAssertEqual(try self.book { $0.forgottenAddresses = self.after }.addresses(with: "").notice, "Rien pour l’instant.")
	}

	// ======= What is asked =======

	func testAWordIsAddedAsOneThatIsOfferedAtOnce() throws {
		let (book, rules) = (try book(), try rules())
		let choices = try XCTUnwrap(try catalog().row("learnTimes")?.values)
		let most = try XCTUnwrap(choices.compactMap { if case .number(let times) = $0 { return times } else { return nil } }.max())
		XCTAssertGreaterThan(most, 2, "more than the usual choice")
		XCTAssertEqual(book.write("", as: " Nouvix\n", rules), .asks(["nouvix": .known(times: most, isKept: true)], said: "« nouvix » est ajouté"))
		XCTAssertEqual(book.write("", as: "ab", rules), .refused("Il faut au moins 3 lettres"))
	}

	func testAWordWrittenAnotherWayKeepsItsUses() throws {
		let (book, rules) = (try book(), try rules())
		XCTAssertNil(book.write("zorblax", as: "Zorblax ", rules), "the same word")
		XCTAssertEqual(
			book.write("zorblax", as: "zorblux", rules),
			.asks(["zorblax": .forgotten, "zorblux": .known(times: 3, isKept: true)], said: "« zorblax » s’écrit « zorblux »"))
		XCTAssertEqual(
			book.write("zorblax", as: "ergoptix", rules),
			.asks(["zorblax": .forgotten, "ergoptix": .known(times: 4, isKept: true)], said: "« zorblax » s’écrit « ergoptix »"), "both add up")
		XCTAssertEqual(
			book.write("parti", as: "partix", rules),
			.asks(["parti": .forgotten, "partix": .known(times: 1, isKept: true)], said: "« parti » s’écrit « partix »"))
	}

	func testAFileAddsItsWords() throws {
		let (book, rules) = (try book(), try rules())
		func brings(_ text: String) -> LearnedBook.Answer { book.bring(Data(text.utf8), rules) }
		XCTAssertEqual(brings("nouvix\t7\n"), .asks(["nouvix": .known(times: 7, isKept: true)], said: "1 mot ajouté"))
		XCTAssertEqual(
			brings("zorblax\t2\nnouvix\t7\nxy\n"),
			.asks(["zorblax": .known(times: 3, isKept: true), "nouvix": .known(times: 7, isKept: true)], said: "2 mots ajoutés, 1 ligne laissée"),
			"a known word never loses its uses")
		XCTAssertEqual(brings("nouvix\t7\nxy\nz\n"), .asks(["nouvix": .known(times: 7, isKept: true)], said: "1 mot ajouté, 2 lignes laissées"))
		XCTAssertEqual(brings("xy\n"), .refused("Aucun mot à ajouter dans ce fichier"))
	}

	func testWhatWasAskedIsTakenBack() throws {
		let book = try book()
		XCTAssertEqual(LearnedBook.forget("zorblax"), .asks(["zorblax": .forgotten], said: "« zorblax » est oublié"))
		XCTAssertEqual(LearnedBook.ban("zorblax"), .asks(["zorblax": .banned], said: "« zorblax » ne sera plus proposé"))
		XCTAssertEqual(LearnedBook.offerAgain("vieux"), .asks(["vieux": .forgotten], said: "« vieux » est proposé de nouveau"))
		let done = book.done(["zorblax": .banned, "vieux": .forgotten, "nouvix": .known(times: 5, isKept: true)], said: "fait")
		XCTAssertEqual(done.said, "fait")
		XCTAssertEqual(done.before, ["zorblax": .known(times: 3, isKept: false), "vieux": .banned, "nouvix": .forgotten])
	}
}
