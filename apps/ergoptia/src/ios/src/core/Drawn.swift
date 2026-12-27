// apps/ergoptia/src/ios/src/core/Drawn.swift

import ErgoptiDictionary

/// The words written by drawing them over the keys: which one was drawn, told by the trace (Glide) and by the words
/// before it.
final class Drawn {
	/// The words the trace proposes, among which the words before choose.
	private static let most = 10
	/// How many words the text before is asked for.
	static let expected = 60
	/// What one point of the score of an expected word gives, and what being expected at all gives, in points.
	private static let expects: Float = 0.12
	private static let atAll = 5
	/// The scores of a word the user types often, and of a name.
	private static let often: UInt8 = 45
	private static let name: UInt8 = 25

	/// Words that come from the user: their tree, and how each is written.
	private struct Own {
		let words: [String]
		let tree: WordTree
		private(set) var written: [Units: String] = [:]

		init(_ words: [String], score: UInt8) throws {
			self.words = words
			// The first one is the most used.
			for word in words.reversed() { written[Units(Casing.lower(word).utf16)] = word }
			tree = try WordTree(written.keys, score: score)
		}
	}

	private let letters: Letters
	private let trees: [WordTree]
	private var typed: Own?
	private var named: Own?

	/// - Parameter trees: The words of the languages the user writes.
	init(_ letters: Letters, trees: [WordTree]) {
		self.letters = letters
		self.trees = trees
	}

	/// What the user types often and the names of the contacts; a tree is made again only when they changed.
	func own(_ often: [String], _ names: [String]) throws {
		if typed?.words != often { typed = try Own(often, score: Drawn.often) }
		if named?.words != names { named = try Own(names, score: Drawn.name) }
	}

	/// The likeliest words first; none when nothing looks like the trace.
	/// - Parameters:
	///   - next: The words expected after the text before, in lower case, each with its score.
	///   - knows: Whether a language has a word.
	func find(
		_ trace: [SIMD2<Float>], keys: [String: SIMD2<Float>], next: [Units: Int], knows: (Units) -> Bool
	) -> [String] {
		var places: [UInt16: SIMD2<Float>] = [:]
		for (letter, place) in keys where letter.utf16.count == 1 { places[letter.utf16.first!] = place }
		let least = next.values.min() ?? 0
		let found = Glide.find(
			trace, keys: places, letters: letters, most: Drawn.most, in: trees + [typed?.tree, named?.tree].compactMap { $0 })
		let ranked = found.map { found in
			let gained = next[found.word].map { Drawn.expects * Float($0 - least + Drawn.atAll) } ?? 0
			return (word: found.word, cost: found.cost - gained)
		}.enumerated().sorted { $0.element.cost != $1.element.cost ? $0.element.cost < $1.element.cost : $0.offset < $1.offset }
		// A name is written as one, after the word it also is, if any: « pierre », then « Pierre ».
		var words: [String] = []
		for word in ranked.map(\.element.word) {
			let own = [typed?.written[word], named?.written[word]].compactMap { $0 }
			let plain = own.isEmpty || knows(word) ? [String(decoding: word, as: UTF16.self)] : []
			for text in plain + own where !words.contains(text) { words.append(text) }
		}
		return words
	}
}
