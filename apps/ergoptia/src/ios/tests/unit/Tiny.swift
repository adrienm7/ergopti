// apps/ergoptia/src/ios/tests/unit/Tiny.swift

import Foundation

@testable import ErgoptiDictionary

/// A French of a few words, for what the whole one hides: each test chooses the words and how often they are said.
enum Tiny {
	static func dictionary(frequent: String = "50\tmot", lexicon: String = "mo\tmot", accents: String = "") -> String {
		"""
		# Words
		@format 1
		@language fr
		@frequent
		\(frequent)
		@lexicon
		\(lexicon)
		@accents\(accents.isEmpty ? "" : "\n" + accents)
		@completions
		@end

		"""
	}

	/// - Parameters:
	///   - words: « score:words », the ones that may be offered.
	///   - others: How many words the dictionary has besides.
	static func context(
		words: String = "60:mot", pairs: String = "^\t60:0", others: Int = 0, grammar: String = "00000000"
	) -> String {
		let count = words.split(separator: "\n").reduce(0) { $0 + $1.drop { $0 != ":" }.split(separator: " ").count } + others
		return """
			# Context
			@format 2
			@language fr
			@words
			\(words)
			@pairs
			\(pairs)
			@triples
			@classes
			\(String(repeating: "00", count: count))
			@grammar
			\(grammar)
			@end

			"""
	}

	static func letters() throws -> Letters { try Letters(Fixtures.text("words/charset.txt")) }

	static func image(_ dictionary: String, _ context: String) throws -> [UInt8] {
		try VocabularyImage.build(dictionary: Array(dictionary.utf8), context: Array(context.utf8), letters: letters())
	}

	/// - Parameter toml: The rules, those of the keyboard when nil.
	static func engine(
		_ toml: String? = nil, dictionary: String = Tiny.dictionary(), context: String = Tiny.context(), user: UserWords? = nil,
		neighbours: [KeyNeighbours.Key] = []
	) throws -> WordEngine {
		let (letters, rules) = (try letters(), try Rules(toml ?? Fixtures.text("words/context.toml")))
		let words = try Vocabulary(WordFile(image(dictionary, context)))
		return try WordEngine(
			letters: letters, rules: rules, languages: [words], guards: [words], neighbours: KeyNeighbours(neighbours),
			user: user ?? UserWords(letters, rules))
	}

	/// The place at the end of a text.
	static func place(_ before: String) throws -> Context {
		Context(before: before, signs: try Rules(Fixtures.text("words/context.toml")).signs(["fr"]), letters: try letters())
	}
}
