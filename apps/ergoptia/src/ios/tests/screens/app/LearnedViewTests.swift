// apps/ergoptia/src/ios/tests/screens/app/LearnedViewTests.swift

import KeyboardCore
import SwiftUI
import XCTest

@testable import KeyboardSettings

/// The pages of what the keyboard learned as the user has them: what they list, and what each button asks of the keyboard.
@MainActor
final class LearnedViewTests: AppPageTests {
	private static let known = """
		{"words": [
			{"word": "kiwi", "times": 9, "last": 1, "isKept": false},
			{"word": "zeste", "times": 2, "last": 3, "isKept": false},
			{"word": "abricot", "times": 4, "last": 2, "isKept": false}
		], "banned": ["navet"], "addresses": ["moi@ergopti.fr", "toi@exemple.org"], "isDamaged": false}
		"""

	private func open(_ page: String, known: String? = LearnedViewTests.known) throws -> AppModel {
		let model = try begin {
			guard let known else { return }
			try Store.files.save(JSONDecoder().decode(LearnedBook.Known.self, from: Data(known.utf8)))
		}
		present(model) {
			WordsRow(title: "Mots")
			AddressesRow(title: "Adresses")
		}
		if !page.isEmpty { try enter(page) }
		return model
	}

	/// The words listed, in their order.
	private var words: [String] {
		screen.all.map(\.id).filter { $0.hasPrefix("word-") && !["word-add", "word-undo", "word-text"].contains($0) }.map { String($0.dropFirst(5)) }
	}

	func testTheRowsSayHowManyThereAre() throws {
		_ = try open("")
		XCTAssertTrue(screen.names.contains { $0.contains("Mots") && $0.contains("3") }, "\(screen.names)")
		XCTAssertTrue(screen.names.contains { $0.contains("Adresses") && $0.contains("2") }, "\(screen.names)")
	}

	func testListsTheWordsInTheOrderAsked() throws {
		_ = try open("known-words")
		XCTAssertEqual(words, ["kiwi", "abricot", "zeste"])
		XCTAssertTrue(try screen.find("word-kiwi").name.contains("Écrit 9 fois"))
		XCTAssertTrue(screen.has("3 mots"))
		try screen.tap("De A à Z")
		XCTAssertEqual(words, ["abricot", "kiwi", "zeste"])
		try screen.tap("Récents")
		XCTAssertEqual(words, ["zeste", "abricot", "kiwi"])
	}

	func testForgetsAWordAndTakesItBack() throws {
		let model = try open("known-words")
		try screen.act("Oublier", on: "word-kiwi")
		XCTAssertEqual(model.wishes["kiwi"]?.state, .forgotten)
		XCTAssertEqual(words, ["abricot", "zeste"])
		XCTAssertTrue(screen.has("« kiwi » est oublié"))
		XCTAssertEqual(Store.files.wishes()["kiwi"]?.state, .forgotten, "the keyboard reads it when it opens")
		try screen.tap("word-undo")
		XCTAssertEqual(words, ["kiwi", "abricot", "zeste"])
		XCTAssertFalse(screen.has("word-undo"))
	}

	func testNeverOffersAWordThenOffersItAgain() throws {
		let model = try open("known-words")
		try screen.act("Ne plus proposer", on: "word-zeste")
		XCTAssertEqual(model.wishes["zeste"]?.state, .banned)
		XCTAssertTrue(screen.has("Proposer « zeste »"))
		try screen.tap("Proposer « navet »")
		XCTAssertEqual(model.wishes["navet"]?.state, .forgotten)
		XCTAssertFalse(screen.has("Proposer « navet »"))
	}

	func testTheSearchKeepsTheWordsThatHoldSomeLetters() throws {
		_ = try open("known-words")
		try write("ki", in: "Chercher un mot appris")
		XCTAssertEqual(words, ["kiwi"])
		XCTAssertTrue(screen.has("1 mot"))
		try write("xyz", in: "Chercher un mot appris")
		XCTAssertEqual(words, [])
		XCTAssertTrue(screen.has("Aucun mot appris ne contient « xyz »."))
	}

	func testAddsAndCorrectsAWord() throws {
		let model = try open("known-words")
		try enter("word-add")
		try write("Ergopti", in: "word-text")
		try enter("Enregistrer")
		XCTAssertTrue(words.contains("ergopti"))
		XCTAssertTrue(screen.has("« ergopti » est ajouté"))
		try enter("word-kiwi")
		XCTAssertTrue(screen.has("Corriger « kiwi »"))
		try write("kiwis", in: "word-text")
		try enter("Enregistrer")
		XCTAssertEqual(model.wishes["kiwi"]?.state, .forgotten)
		XCTAssertEqual(model.wishes["kiwis"]?.state, .known(times: 9, isKept: true))
		try enter("word-add")
		try write("deux mots", in: "word-text")
		try enter("Enregistrer")
		XCTAssertEqual(model.problem, "Un seul mot, sans espace ni ponctuation")
	}

	func testGivingUpChangesNoWord() throws {
		let model = try open("known-words")
		try enter("word-kiwi")
		try write("autre", in: "word-text")
		try enter("Annuler")
		XCTAssertTrue(model.wishes.isEmpty)
		XCTAssertEqual(words, ["kiwi", "abricot", "zeste"])
	}

	func testSaysWhatIsMissing() throws {
		_ = try open("known-words", known: nil)
		XCTAssertTrue(screen.has("iOS ne laisse le clavier donner cette liste à l’application qu’avec l’accès complet."))
		XCTAssertTrue(screen.has("Aucun mot appris pour l’instant."))
		XCTAssertFalse(screen.has("Exporter les mots"), "there is nothing to put in a file")
		_ = try open("known-words", known: #"{"words": [], "banned": [], "addresses": [], "isDamaged": true}"#)
		XCTAssertTrue(screen.names.contains { $0.hasPrefix("La liste était abîmée") })
	}

	func testShowsThousandsOfWordsAFewAtATime() throws {
		let most = Tuning.Words.shown
		// Letters alone: a learned word has no digit.
		let many = (0...most).map { (i: Int) -> String in
			let name = String(i, radix: 2).replacingOccurrences(of: "0", with: "a").replacingOccurrences(of: "1", with: "b")
			return #"{"word": "mot\#(name)", "times": 1, "last": \#(i), "isKept": false}"#
		}
		_ = try open("known-words", known: #"{"words": [\#(many.joined(separator: ","))], "banned": [], "addresses": []}"#)
		XCTAssertTrue(screen.has("\(most + 1) mots"))
		let list = screen.list
		let before = (0..<list.numberOfSections).map(list.numberOfItems).max()!
		XCTAssertEqual(before, most + 1, "the words, then the button for the others")
	}

	func testAFileOfWordsIsReadWhereItIs() throws {
		let model = try open("known-words")
		let file = FileManager.default.temporaryDirectory.appendingPathComponent("mots.txt")
		try Data("pamplemousse\t3\n12\n".utf8).write(to: file)
		model.send(model.book.bring(try model.read(file), model.learnedRules))
		screen.settle()
		XCTAssertTrue(words.contains("pamplemousse"))
		XCTAssertTrue(screen.has("Mots ajoutés : 1\nLignes qui ne sont pas des mots : 1"))
		try FileManager.default.removeItem(at: file)
		XCTAssertThrowsError(try model.read(file))
	}

	func testListsAndFindsTheAddresses() throws {
		_ = try open("known-addresses")
		XCTAssertEqual(screen.names.filter { $0.contains("@") }, ["moi@ergopti.fr", "toi@exemple.org"])
		try write("exemple", in: "Chercher")
		XCTAssertEqual(screen.names.filter { $0.contains("@") }, ["toi@exemple.org"])
		try write("rien", in: "Chercher")
		XCTAssertTrue(screen.has("Rien ne correspond."))
	}
}
