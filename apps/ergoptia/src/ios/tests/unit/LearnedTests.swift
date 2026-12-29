// apps/ergoptia/src/ios/tests/unit/LearnedTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The page of the learned words: what the keyboard tells the app, and what the app asks of the keyboard.
final class LearnedTests: XCTestCase {
	private func rules() throws -> LearnedRules { try LearnedRules(charset: Fixtures.text("words/charset.txt"), rules: Fixtures.text("words/context.toml")) }

	private func list(_ words: WordService, _ wishes: [String: Wish] = [:]) -> LearnedList {
		LearnedList(words: words.known.words, banned: words.known.banned, wishes: wishes)
	}

	func testTheListSaysHowOftenAndWhen() throws {
		let words = try Fixtures.words()
		for text in ["zorblax", "zorblax", "zorblax", "Ergoptix", "étoilix", "étoilix"] { words.learn(text) }
		let again = try Fixtures.words(learned: words.learned)
		let list = list(again)
		XCTAssertEqual(list.words.map(\.word), ["zorblax", "étoilix", "ergoptix"])
		XCTAssertEqual(list.found("", .recent).map(\.word), ["étoilix", "ergoptix", "zorblax"])
		XCTAssertEqual(list.found("", .alphabet).map(\.word), ["ergoptix", "étoilix", "zorblax"])
		XCTAssertEqual(list.found(" ETO", .frequent).map(\.word), ["étoilix"])
		XCTAssertEqual(list.file, "zorblax\t3\nétoilix\t2\nergoptix\t1\n")
		let today = LearnedWord.day()
		XCTAssertEqual(list.words[0].used(least: 2), "Écrit 3 fois, aujourd’hui")
		XCTAssertEqual(list.words[2].used(least: 2, today: today + 1), "Écrit 1 fois, hier. Pas encore proposé")
		XCTAssertEqual(list.words[1].used(least: 2, today: today + 5), "Écrit 2 fois, il y a 5 jours")
		XCTAssertEqual(LearnedWord(word: "mot", times: 2, last: 1, day: nil, isKept: false).used(least: 2), "Écrit 2 fois")
	}

	/// The app shows at once what the keyboard will hold once it did it.
	func testWhatIsAskedIsShownThenDone() throws {
		let words = try Fixtures.words()
		for text in ["zorblax", "zorblax", "ergoptix", "ergoptix", "vieux", "vieux"] { words.learn(text) }
		let wishes: [String: Wish] = [
			"zorblax": Wish(.forgotten), "ergoptix": Wish(.banned), "nouvix": Wish(.known(times: 5, isKept: true)), "a@b.fr": Wish(.forgotten)
		]
		let shown = list(words, wishes)
		XCTAssertEqual(shown.words.map(\.word), ["nouvix", "vieux"])
		XCTAssertEqual(shown.banned, ["ergoptix"])
		XCTAssertEqual(shown.state("nouvix"), .known(times: 5, isKept: true))
		XCTAssertEqual([shown.state("ergoptix"), shown.state("zorblax")], [.banned, .forgotten])
		words.fulfil(wishes.filter { !Addresses.isAddress($0.key) })
		let done = list(try Fixtures.words(learned: words.learned))
		XCTAssertEqual(done.words.map { "\($0.word) \($0.times) \($0.isKept)" }, shown.words.map { "\($0.word) \($0.times) \($0.isKept)" })
		XCTAssertEqual(done.banned, shown.banned)
		XCTAssertTrue(words.suggest("nouv", max: 3).contains("nouvix"))
		// Taking all of it back leaves the words as they were.
		words.fulfil(["zorblax": Wish(.known(times: 2, isKept: false)), "ergoptix": Wish(.known(times: 2, isKept: false)), "nouvix": Wish(.forgotten)])
		XCTAssertEqual(Set(list(words).words.map { "\($0.word) \($0.times)" }), ["zorblax 2", "ergoptix 2", "vieux 2"])
		XCTAssertTrue(words.known.banned.isEmpty)
	}

	func testAWishIsDoneOnce() {
		let (old, written, new) = (Date(timeIntervalSince1970: 10), Date(timeIntervalSince1970: 20), Date(timeIntervalSince1970: 30))
		let wishes = ["a": Wish(.forgotten, date: old), "b": Wish(.banned, date: new)]
		XCTAssertEqual(Set(Wish.left(wishes, since: nil, forgotten: nil).keys), ["a", "b"])
		XCTAssertEqual(Set(Wish.left(wishes, since: written, forgotten: nil).keys), ["b"])
		XCTAssertEqual(Set(Wish.left(wishes, since: nil, forgotten: written).keys), ["b"], "all was forgotten since")
	}

	func testOnlyAWordMayBeAdded() throws {
		let rules = try rules()
		for word in ["ergoptix", "aujourd’hui", "Zoé"] { XCTAssertNil(rules.refusal(word), word) }
		XCTAssertEqual(rules.refusal("ab"), "Il faut au moins 3 lettres")
		XCTAssertEqual(rules.refusal(String(repeating: "a", count: 31)), "Un mot a 30 lettres au plus")
		XCTAssertEqual(rules.refusal("abc1"), "Un mot appris ne contient pas de chiffre")
		for word in ["deux mots", "mot.", "-mot"] { XCTAssertEqual(rules.refusal(word), "Un seul mot, sans espace ni ponctuation", word) }
		for word in ["слово", "porte-clés"] {
			XCTAssertEqual(rules.refusal(word), "Ce mot a un signe que les suggestions ne connaissent pas", "the engine learns no such word")
		}
	}

	func testAFileGivesItsWords() throws {
		let (words, left) = try rules().read("ergoptix\t7\r\n\nzorblax\nZorblax\t2\nxy\nmot faux\t3\nautre\tbeaucoup\n", added: 5)
		XCTAssertEqual(words, ["ergoptix": 7, "zorblax": 5, "autre": 5])
		XCTAssertEqual(left, 2)
	}
}
