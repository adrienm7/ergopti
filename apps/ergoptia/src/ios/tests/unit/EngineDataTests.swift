// apps/ergoptia/src/ios/tests/unit/EngineDataTests.swift

import Foundation
import XCTest

@testable import ErgoptiDictionary

/// The data of the word engine: a damaged file is refused with a reason, never read past its end.
final class EngineDataTests: XCTestCase {
	private func assertRefused<T>(_ reason: String, line: UInt = #line, _ read: () throws -> T) {
		XCTAssertThrowsError(try read(), reason, line: line) { XCTAssertTrue("\($0)".contains(reason), "« \($0) » without « \(reason) »", line: line) }
	}

	// ======= Texts =======

	func testTheAlphabetIsReadWholeOrNot() throws {
		for line in ["é", "é É", "é É e x", "ab É e", "é AB e"] { assertRefused("charset.txt: malformed line « \(line) »") { try Letters(line) } }
		let none = try Letters("# nothing\n")
		XCTAssertEqual(none.all, [])
		XCTAssertNil(none.toLower(Units("a".utf16)))
		let letters = try Letters("a A a\né É e")
		XCTAssertEqual(letters.write([], .title), [])
		XCTAssertEqual(letters.write(Units("éa".utf16), .title), Units("Éa".utf16))
		XCTAssertEqual(letters.write(Units("éa".utf16), .upper), Units("ÉA".utf16))
	}

	func testTheRulesAreReadWholeOrNot() throws {
		assertRefused("context.toml: « a »") { try Rules("[t]\na") }
		assertRefused("context.toml: « a = { quiet } »") { try Rules("[t]\na = { quiet }") }
		let rules = try Rules("[t]\na = many\nb = 3\n# c = 4")
		XCTAssertEqual(try rules.number("t.b"), 3)
		assertRefused("context.toml: t.c is missing") { try rules.number("t.c") }
		assertRefused("context.toml: t.a is no whole number") { try rules.number("t.a") }
	}

	/// The lists of a language that go together have as many lines.
	func testTheListsOfALanguageGoTogether() throws {
		let toml = try Fixtures.text("words/context.toml")
		XCTAssertNoThrow(try Tiny.engine(toml))
		let endings = toml.replacingOccurrences(of: #"agreed_endings = \["s x z", "#, with: "agreed_endings = [", options: .regularExpression)
		assertRefused("as many endings as words") { try Tiny.engine(endings) }
		let verbs = toml.replacingOccurrences(of: "\"suis es est sommes êtes sont /", with: "\"suis es est sommes êtes /")
		assertRefused("one form for each of 6 persons") { try Tiny.engine(verbs) }
	}

	// ======= Images =======

	func testAnImageIsBuiltFromWholeTextsOnly() throws {
		let (words, context) = (Tiny.dictionary(), Tiny.context())
		XCTAssertNoThrow(try Tiny.image(words, context))
		func changed(_ text: String, _ old: String, _ new: String) -> String {
			XCTAssertTrue(text.contains(old), old)
			return text.replacingOccurrences(of: old, with: new)
		}
		assertRefused("words without a score") { try Tiny.image(words, changed(context, "60:mot", "mot")) }
		assertRefused("words without a score") { try Tiny.image(words, changed(context, "60:mot", "x:mot")) }
		assertRefused("a word with other signs than letters: « m0t »") { try Tiny.image(words, changed(context, "60:mot", "60:m0t")) }
		assertRefused("the context of en beside the words of fr") { try Tiny.image(words, changed(context, "@language fr", "@language en")) }
		assertRefused("word data of another format") { try Tiny.image(changed(words, "@format 1", "@format 9"), context) }
		assertRefused("word data without @language") { try Tiny.image(changed(words, "@language fr", "@tongue fr"), context) }
		assertRefused("3 classes for 1 words of fr") { try Tiny.image(words, changed(context, "@classes\n00", "@classes\n000000")) }
		assertRefused("no hexadecimal digit") { try Tiny.image(words, changed(context, "@classes\n00", "@classes\n0z")) }
		assertRefused("word data cut short: no @triples after @pairs") { try Tiny.image(words, changed(context, "@triples", "@others")) }
	}

	func testADamagedImageIsRefused() throws {
		let good = try Tiny.image(Tiny.dictionary(), Tiny.context())
		XCTAssertTrue(try Vocabulary(WordFile(good)).knows(Units("mot".utf16)))
		assertRefused("a vocabulary image of another format") { try Vocabulary(WordFile(Array(good.prefix(8)))) }
		var other = good
		other[0] ^= 1
		assertRefused("a vocabulary image of another format") { try Vocabulary(WordFile(other)) }
		// The last section is cut, then the first one is said to stand where the header is, then to have no length.
		assertRefused("a vocabulary image cut short at grammar") { try Vocabulary(WordFile(Array(good.dropLast(4)))) }
		var (inHead, negative) = (good, good)
		inHead.replaceSubrange(4..<8, with: [0, 0, 0, 0])
		assertRefused("cut short at language") { try Vocabulary(WordFile(inHead)) }
		negative.replaceSubrange(8..<12, with: [0xFF, 0xFF, 0xFF, 0xFF])
		assertRefused("cut short at language") { try Vocabulary(WordFile(negative)) }
		assertRefused("a grammar of 3 scores") { try Vocabulary(WordFile(Tiny.image(Tiny.dictionary(), Tiny.context(grammar: "000000")))) }
	}

	func testATreeHoldsEveryWordOfItsImage() throws {
		let image = try Vocabulary(WordFile(Tiny.image(Tiny.dictionary(frequent: "70\tmotte\n0\tmoi", lexicon: "mo\tmot moule"), Tiny.context(others: 2))))
		let bytes = WordTree.build(image)
		let tree = try WordTree(WordFile(bytes))
		var words: [String: UInt8] = [:]
		func walk(_ node: Int, _ start: Units) {
			let word = start + [tree.letters[node]]
			if tree.scores[node] > 0 { words[String(decoding: word, as: UTF16.self)] = tree.scores[node] }
			for child in Int(tree.children[node])..<Int(tree.children[node + 1]) { walk(child, word) }
		}
		for child in Int(tree.children[0])..<Int(tree.children[1]) { walk(child, []) }
		var known: [String: Int] = [:]
		image.each { known[$0] = $1 }
		XCTAssertEqual(Set(words.keys), Set(known.keys))
		XCTAssertTrue(words.keys.contains("motte"))
		XCTAssertEqual(words["motte"], 70)
		XCTAssertGreaterThan(try XCTUnwrap(words["moi"]), 0, "a word nobody counted may still be drawn")
	}

	func testADamagedTreeIsRefused() throws {
		let good = WordTree.build(try Vocabulary(WordFile(Tiny.image(Tiny.dictionary(), Tiny.context()))))
		assertRefused("a tree of words of another format") { try WordTree(WordFile([])) }
		assertRefused("a tree of words of another format") { try WordTree(WordFile(good.map { ~$0 })) }
		assertRefused("a tree of words cut short") { try WordTree(WordFile(good.dropLast())) }
		var none = good
		none.replaceSubrange(4..<8, with: [0, 0, 0, 0])
		assertRefused("a tree of words cut short") { try WordTree(WordFile(none)) }
	}

	// ======= Files =======

	func testAFileThatCannotBeMappedIsAnError() throws {
		let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: folder) }
		let (file, empty) = (folder.appendingPathComponent("words"), folder.appendingPathComponent("empty"))
		try Data([1, 2, 3]).write(to: file)
		try Data().write(to: empty)
		let read = try WordFile(path: file.path)
		withExtendedLifetime(read) { XCTAssertEqual(Array(read.bytes), [1, 2, 3]) }
		assertRefused("cannot be opened") { try WordFile(path: file.path + "s") }
		assertRefused("empty or unreadable") { try WordFile(path: empty.path) }
		assertRefused("cannot be mapped") { try WordFile(path: folder.path) }
	}
}
