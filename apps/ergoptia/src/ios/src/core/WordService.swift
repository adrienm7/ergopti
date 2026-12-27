// apps/ergoptia/src/ios/src/core/WordService.swift

import ErgoptiDictionary
import Foundation

/// The words the keyboard expects: which come next, which letter follows, and
/// what a finished word should have been. The decisions are those of the shared
/// engine; this remembers where the fingers fell on the word being typed.
public final class WordService {
	/// The longest word whose touches are kept.
	private static let longest = 40

	/// What is known of what follows a finished word.
	public enum Following {
		/// More text may come.
		case open
		/// The sentence ends there.
		case end
		/// A comma, a quote or a bracket.
		case cut
		case word(String)
	}

	/// What stands before two words that the user parted again, in the text of `learned`.
	private static let partedMark = "parted\t"

	/// What stands before a word never to offer again, in the same text.
	private static let bannedMark = "banned\t"

	private let engine: WordEngine
	/// The words that the user asked never to see again, in lower case.
	private var banned: Set<String> = []
	/// The words cut in two that the user gave back, in lower case: they stay two.
	private var parted: Set<String> = []
	/// The words to draw, nil while the user does not want them.
	private let drawing: Drawn?
	private let letters: Letters
	private let user: UserWords
	private let signs: Context.Signs
	private let strength: Strength
	/// Whether French is among the languages the user writes.
	let writesFrench: Bool
	/// The letters just typed on the keys, and where each finger fell.
	private var touched: [(letter: UInt16, touch: WordEngine.Touch)] = []
	/// Where they fell for the last words, which the next one may still correct, the last one first.
	private var earlier: [(word: Units, touches: [WordEngine.Touch])] = []
	private static let mostEarlier = 4

	/// - Parameters:
	///   - charset: The content of charset.txt.
	///   - rules: The content of context.toml.
	///   - images: Every vocabulary the app carries; a language that is off still says which words exist.
	///   - trees: The words of the languages the user writes, to draw them; none to write by touches alone.
	///   - offered: The languages the user writes.
	///   - learnedAfter: How many times a word is typed before it is offered.
	///   - learned: What `learned` gave the last time.
	public init(
		charset: String, rules: String, images: [WordFile], trees: [WordFile] = [], offered: Set<String>, strength: Strength, learnedAfter: Int,
		learned: String
	) throws {
		letters = try Letters(charset)
		let rules = try Rules(rules)
		user = try UserWords(letters, rules)
		user.setMinTimes(learnedAfter)
		let lines = learned.split(separator: "\n")
		parted = Set(lines.filter { $0.hasPrefix(WordService.partedMark) }.map { String($0.dropFirst(WordService.partedMark.count)) })
		banned = Set(lines.filter { $0.hasPrefix(WordService.bannedMark) }.map { String($0.dropFirst(WordService.bannedMark.count)) })
		let marks = [WordService.partedMark, WordService.bannedMark]
		try user.load(lines.filter { line in !marks.contains(where: line.hasPrefix) }.map { $0 + "\n" }.joined())
		let every = try images.map(Vocabulary.init)
		signs = try rules.signs(offered)
		engine = try WordEngine(
			letters: letters, rules: rules, languages: every.filter { offered.contains($0.language) }, guards: every,
			neighbours: KeyNeighbours([]), user: user)
		drawing = trees.isEmpty ? nil : Drawn(letters, trees: try trees.map(WordTree.init))
		self.strength = strength
		writesFrench = offered.contains("fr")
	}

	/// What the user's typing taught, to keep for the next time.
	public var learned: String {
		user.save() + parted.sorted().map { "\(WordService.partedMark)\($0)\n" }.joined()
			+ banned.sorted().map { "\(WordService.bannedMark)\($0)\n" }.joined()
	}

	/// Never offers a word again, and forgets that it was learned. It may still be typed.
	public func ban(_ word: String) {
		forget(word)
		banned.insert(word.lowercased())
	}

	private func isAllowed(_ word: String) -> Bool { banned.isEmpty || !banned.contains(word.lowercased()) }

	/// The first words that may be offered, among more than asked: a word sent away leaves its place to the next one.
	private func allowed(_ words: [String], _ max: Int) -> [String] { Array(words.lazy.filter(isAllowed).prefix(max)) }
	private var spare: Int { min(banned.count, WordService.mostSpare) }
	private static let mostSpare = 6

	/// Where the letters stand, in key widths.
	public func place(_ keys: [KeyNeighbours.Key]) { engine.neighbours = KeyNeighbours(keys) }

	private func context(_ before: String) -> Context {
		Context(before: WordService.apart(before), signs: signs, letters: letters)
	}

	private static func units(_ text: some StringProtocol) -> Units { Units(text.utf16) }

	/// As the dictionaries write it: « coeur ».
	private static func apart(_ text: String) -> String {
		text.replacing("œ", with: "oe").replacing("Œ", with: "Oe")
	}

	/// The word being typed at the end of a text, without « l’ » or « qu’ ».
	public func word(_ before: String) -> String {
		var left = context(before).typed.count
		var word = before.unicodeScalars.suffix(0)
		while left > 0 {
			word = before.unicodeScalars.suffix(word.count + 1)
			left -= word.first == "œ" || word.first == "Œ" ? 2 : 1
		}
		return String(word)
	}

	public func startsSentence(_ before: String) -> Bool { context(before).startsSentence }

	/// The likeliest words: the next one after a space, else the ends of the one being typed.
	public func suggest(_ before: String, max: Int) -> [String] {
		guard max > 0 else { return [] }
		return allowed(engine.suggest(context(before), strength, count: max + spare).map { written($0.text, before) }, max)
	}

	/// The word the user types most among those that go on with the one that ends a text, in its capitals; or nil.
	func learned(from before: String) -> String? {
		let typed = context(before).typed
		guard let lower = letters.toLower(typed), let word = user.usual(from: lower) else { return nil }
		let text = written(String(decoding: letters.write(word, letters.shape(typed)), as: UTF16.self), before)
		return isAllowed(text) ? text : nil
	}

	/// What the word that ends a text could have been, right or not.
	public func alternatives(_ before: String, max: Int) -> [String] {
		max > 0 ? allowed(engine.alternatives(context(before), count: max + spare).map { written($0, before) }, max) : []
	}

	/// The share of each letter to come.
	public func nextLetters(_ before: String) -> [String: Float] {
		Dictionary(uniqueKeysWithValues: engine.nextLetters(context(before)).map {
			(String(decoding: [$0.key], as: UTF16.self), $0.value)
		})
	}

	/// Whether a word is among those expected most after a text.
	func expects(_ word: String, after before: String, among count: Int) -> Bool {
		let word = letters.toLower(WordService.units(word))
		return engine.suggest(context(before), strength, count: count).contains {
			letters.toLower(WordService.units($0.text)) == word
		}
	}

	/// Whether the user draws words.
	var draws: Bool { drawing != nil }

	/// The words a finger drew over the keys, the likeliest first, in the text that stands before them.
	/// - Parameters:
	///   - keys: The middle of the key that writes each letter, in the unit of the trace: the width of a key.
	///   - names: Those of the contacts.
	func drawn(
		_ trace: [SIMD2<Float>], keys: [String: SIMD2<Float>], after before: String, names: [String]
	) throws -> [String] {
		guard let drawing, trace.count > 1 else { return [] }
		try drawing.own(user.all(), names)
		var next: [Units: Int] = [:]
		for word in engine.suggest(context(before), strength, count: Drawn.expected) {
			if let lower = letters.toLower(WordService.units(word.text)) { next[lower] = word.score }
		}
		return drawing.find(trace, keys: keys, next: next, knows: engine.knows).map { written($0, before) }.filter(isAllowed)
	}

	/// What follows a word, as the engine is told it; nil when it is a word that no language has.
	private func told(_ next: Following) -> Units?? {
		switch next {
		case .open: return .some(nil)
		case .end: return Context.start
		case .cut: return Context.break
		case .word(let word):
			guard let lower = letters.toLower(WordService.units(WordService.apart(word))), engine.knows(lower) else { return nil }
			return lower
		}
	}

	/// What a finished word should have been, or nil.
	public func correct(_ before: String, next: Following = .open) -> String? {
		let context = context(before)
		// Nobody types « œ » by mistake.
		if WordService.isJoined(word(before)) { return unmixed(word(before)) }
		guard let next = told(next),
			let made = engine.correct(context, next: next, strength, touches: touches(context.typed))
		else { return nil }
		// A word left before its end is not a longer way to write a shorter one.
		if made.text.utf16.count < context.typed.count {
			let start = letters.toLower(context.typed).map(letters.fold) ?? []
			let isBegun = engine.suggest(context, strength).contains {
				(letters.toLower(WordService.units($0.text)).map(letters.fold) ?? []).starts(with: start)
			}
			if isBegun { return nil }
		}
		let text = written(made.text, before)
		return isAllowed(text) ? text : nil
	}

	/// What the word that ends a text should have been, now that the word after it is known; or nil.
	/// - Parameter typed: What the keys wrote there, which a correction may have changed since.
	public func correct(_ before: String, typed: String, next: Following) -> String? {
		guard !WordService.isJoined(typed), let next = told(next) else { return nil }
		let text = String(before.unicodeScalars.dropLast(word(before).unicodeScalars.count)) + typed
		let context = context(text)
		let touches = earlier.first { $0.word == context.typed }?.touches
		return engine.correct(context, next: next, strength, touches: touches).map { written($0.text, text) }
	}

	/// The one word that a space cut in two at the end of a text, with the capital of its first part; or nil.
	/// - Parameters:
	///   - before: The text, both parts as the keys wrote them.
	///   - first: The first of them.
	func joined(_ before: String, first: String, next: Following) -> String? {
		guard !WordService.isJoined(before), let next = told(next) else { return nil }
		let context = context(before)
		guard let made = engine.join(context, next: next, strength) else { return nil }
		let shape = letters.shape(WordService.units(first))
		return written(String(decoding: letters.write(WordService.units(made.text), shape), as: UTF16.self), before)
	}

	/// The user parted two words again that a correction had joined.
	func part(_ both: String) { parted.insert(both.lowercased()) }

	func isParted(_ both: String) -> Bool { parted.contains(both.lowercased()) }

	private static func isJoined(_ word: String) -> Bool { word.contains { $0 == "œ" || $0 == "Œ" } }

	/// « œ » stands before u or i in French words: « cœru » can only be « cœur ». Nil when nothing is out of order.
	private func unmixed(_ word: String) -> String? {
		var signs = Array(word)
		guard writesFrench, !knows(word), let i = signs.firstIndex(where: { $0 == "œ" || $0 == "Œ" }), i + 2 < signs.count,
			"uiUI".contains(signs[i + 2])
		else { return nil }
		signs.swapAt(i + 1, i + 2)
		return knows(String(signs)) ? String(signs) : nil
	}

	/// Whether a language, or the user, has this word.
	func knows(_ word: String) -> Bool {
		letters.toLower(WordService.units(WordService.apart(word))).map(engine.knows) ?? false
	}

	/// Whether two words differ by their accents alone.
	func isSameButAccents(_ a: String, _ b: String) -> Bool {
		guard let a = letters.toLower(WordService.units(a)), let b = letters.toLower(WordService.units(b)) else { return false }
		return letters.fold(a) == letters.fold(b)
	}

	/// A word as it is written: « cœur » in French, and with the apostrophe the user types.
	private func written(_ word: String, _ before: String) -> String {
		var text = word
		if writesFrench {
			for (apart, joined) in [("oeu", "œu"), ("Oeu", "Œu"), ("oeil", "œil"), ("Oeil", "Œil")] {
				text = text.replacing(apart, with: joined)
			}
		}
		return before.contains("'") && !before.contains("’") ? text.replacing("’", with: "'") : text
	}

	// ======= Learning =======

	/// Remembers the word that ends a text.
	public func learn(_ before: String) {
		let context = context(before)
		if !context.typed.isEmpty { user.learn(context, context.typed) }
	}

	/// The user took back the correction of a word.
	public func keep(_ word: String) {
		banned.remove(word.lowercased())
		user.keep(WordService.units(word))
	}

	public var words: [String] { user.all() }

	public func forget(_ word: String) { user.forget(WordService.units(word)) }

	// ======= Where the fingers fell =======

	/// A letter was typed by a finger that fell there, in key widths.
	public func touch(_ letter: String, x: Float, y: Float) {
		guard letter.utf16.count == 1 else { return lift() }
		if touched.count == WordService.longest { lift() }
		touched.append((letter.utf16.first!, .init(x: x, y: y)))
	}

	/// The last letter was erased.
	public func erase() { _ = touched.popLast() }

	/// The next letters begin another word.
	public func lift() {
		if touched.isEmpty { return }
		earlier = Array(([(touched.map(\.letter), touched.map(\.touch))] + earlier).prefix(WordService.mostEarlier))
		touched = []
	}

	/// Where the fingers fell for a word, or nil when it was not typed letter by letter on the keys.
	private func touches(_ word: Units) -> [WordEngine.Touch]? {
		let last = touched.suffix(word.count)
		return !word.isEmpty && last.map(\.letter) == word ? last.map(\.touch) : nil
	}
}
