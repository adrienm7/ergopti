// apps/ergoptia/src/ios/tests/unit/LearnedTests.swift

import ErgoptiDictionary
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
		XCTAssertEqual(list.file(try rules()), "# learned words, version 1\nzorblax\t3\nétoilix\t2\nergoptix\t1\n")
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

	/// A file goes from one phone to another: nothing known is lost, and what this one says wins.
	func testAFileGivesItsWords() throws {
		let (rules, words) = (try rules(), try Fixtures.words())
		for text in ["zorblax", "zorblax", "vieux"] { words.learn(text) }
		words.ban("ergoptix")
		let here = list(words)
		let file = "# learned words, version 1\nZorblax\t7\r\nnouvix\t3\nvieux\t1\nergoptix\t9\n!truquix\nmot faux\t3\nслово\t2\n"
		let change = here.change(try rules.file(Data(file.utf8)), rules, least: 2)
		XCTAssertEqual(
			change.said,
			"Mots ajoutés : 1\nMots tapés plus souvent : 1\nMots à ne jamais proposer : 1\nMots déjà présents : 2\nLignes qui ne sont pas des mots : 2")
		words.fulfil(change.states.mapValues { Wish($0) })
		let now = list(words)
		XCTAssertEqual(Set(now.words.map { "\($0.word) \($0.times)" }), ["zorblax 7", "nouvix 3", "vieux 1"])
		XCTAssertEqual(now.banned, ["ergoptix", "truquix"])
		XCTAssertEqual(now.file(rules), "# learned words, version 1\nzorblax\t7\nnouvix\t3\nvieux\t1\n!ergoptix\n!truquix\n")
		XCTAssertTrue(now.change(try rules.file(Data(now.file(rules).utf8)), rules, least: 2).states.isEmpty, "the same file again changes nothing")
	}

	/// A word sent away stays so, whichever apostrophe it was sent away or is typed with.
	func testAWordSentAwayHasOneSpelling() throws {
		let words = try Fixtures.words()
		words.ban("Prud'hommix")
		XCTAssertEqual(words.known.banned, ["prud’hommix"])
		let file = LearnedFile.text(times: ["prud'hommix": 4, "nouvix": 2], never: Set(words.known.banned), try rules().limits)
		XCTAssertEqual(file, "# learned words, version 1\nnouvix\t2\n!prud’hommix\n")
		words.fulfil(["prud'hommix": Wish(.forgotten)])
		XCTAssertEqual(words.known.banned, [])
	}

	/// A full memory forgets no word for those of a file: they are left out, and said to be.
	func testAFileTakesNoPlaceOfAnother() throws {
		var rules = try rules()
		rules.mostKept = 2
		let words = try Fixtures.words()
		words.learn("zorblax")
		let change = list(words).change(try rules.file(Data("nouvix\t3\ngrandix\t9\n".utf8)), rules, least: 2)
		XCTAssertEqual(change.times, ["grandix": 9])
		XCTAssertEqual(change.said, "Mots ajoutés : 1\nMots sans place : 1")
	}

	func testAFileThatIsNotOneChangesNothing() throws {
		let (rules, here) = (try rules(), LearnedList(words: [], banned: [], wishes: [:]))
		func why(_ data: Data) -> String? {
			let (states, said) = here.bring(data, rules, least: 2)
			return states.isEmpty ? said : nil
		}
		XCTAssertNil(why(Data("zorblax\n".utf8)))
		XCTAssertEqual(why(Data("# learned words, version 2\nzorblax\n".utf8)), Texts.Learned.importNewer)
		XCTAssertEqual(why(Data("12\nслово\n".utf8)), Texts.Learned.importEmpty)
		XCTAssertEqual(why(Data([0xFF, 0xFE, 0x41])), Texts.Learned.importNotText)
		XCTAssertEqual(why(Data(repeating: 0x61, count: Tuning.Learned.importMostBytes + 1)), Texts.Learned.importTooBig)
	}

	/// Words typed as often go by their letters, in the file and to the last places; a word never to offer that the memory
	/// cannot write is refused like any other.
	func testWordsTypedAsOftenGoByTheirLetters() throws {
		let rules = try rules()
		let words = ["plouf": 3, "broum": 3, "zorblax": 9]
		XCTAssertEqual(LearnedFile.text(times: words, never: [], rules.limits).split(separator: "\n").dropFirst().map(String.init), ["zorblax\t9", "broum\t3", "plouf\t3"])
		let file = try LearnedFile(Data("plouf\t3\nbroum\t3\n!splotch\n!grumf\n".utf8), rules.limits)
		let change = file.change(.init(times: [:], never: [], room: 1, neverRoom: 1, least: 1))
		XCTAssertEqual(change.times, ["broum": 3])
		XCTAssertEqual(change.never, ["grumf"])
		XCTAssertEqual(change.full, 2)
		let kept = try file.kept { $0 == "splotch" ? nil : $0 }
		XCTAssertEqual(kept.never, ["grumf"])
		XCTAssertEqual(kept.refused, 1)
	}
}
