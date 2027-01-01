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
		let ink: InkTree
		private(set) var written: [Units: String] = [:]

		init(_ words: [String], score: UInt8, _ elisions: [String]) throws {
			self.words = words
			// The first one is the most used.
			for word in words.reversed() { written[Units(Casing.lower(word).utf16)] = word }
			tree = try WordTree(written.keys, score: score)
			ink = try InkTree(tree, after: elisions)
		}
	}

	private let letters: Letters
	private let trees: [WordTree]
	private let inks: [InkTree]
	/// What the languages of the user elide, before their own words too.
	private let elisions: [String]
	private var typed: Own?
	private var named: Own?

	/// - Parameters:
	///   - trees: The words of the languages the user writes.
	///   - elisions: What each of them elides; none when no ink is read.
	init(_ letters: Letters, trees: [WordTree], elisions: [[String]] = []) throws {
		self.letters = letters
		self.trees = trees
		self.elisions = Array(Set(elisions.joined())).sorted()
		inks = try zip(trees, elisions).map { try InkTree($0, after: $1) }
	}

	/// What the user types often and the names of the contacts; a tree is made again only when they changed.
	func own(_ often: [String], _ names: [String]) throws {
		if typed?.words != often { typed = try Own(often, score: Drawn.often, elisions) }
		if named?.words != names { named = try Own(names, score: Drawn.name, elisions) }
	}

	/// The words that ink may be.
	var ink: InkWords { InkWords(trees: inks + [typed?.ink, named?.ink].compactMap { $0 }) }

	/// How the user writes a word given in small letters.
	func written(_ word: String) -> String? { typed?.written[Units(word.utf16)] ?? named?.written[Units(word.utf16)] }

	/// The readings of a word written by hand, in the order that the text before gives them.
	/// - Parameters:
	///   - next: The words expected after an elision, or after the text before when it is empty.
	///   - certain: The score of what is sure to come.
	func order(_ readings: [InkReading], certain: Int, next: (String) -> [Units: Int]) -> [InkReading] {
		let plain = next("")
		let least = plain.values.min() ?? 0
		var after: [String: [Units: Int]] = ["": plain]
		func cost(_ reading: InkReading) -> Float {
			let (head, word) = (String(reading.word.prefix(reading.elided)), Units(reading.word.dropFirst(reading.elided).utf16))
			var lost = 0
			if !head.isEmpty {
				// What is elided is a word of its own, then another follows it: both have to be expected.
				guard let first = plain[Units(head.utf16)] else { return reading.cost }
				lost = certain - first
			}
			let then = after[head] ?? next(head)
			after[head] = then
			guard let score = then[word], score - lost >= least else { return reading.cost }
			return reading.cost - Drawn.expects * Float(score - lost - least + Drawn.atAll)
		}
		return readings.map { ($0, cost($0)) }.enumerated().sorted {
			$0.element.1 != $1.element.1 ? $0.element.1 < $1.element.1 : $0.offset < $1.offset
		}.map(\.element.0)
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
