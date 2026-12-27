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

	private let engine: WordEngine
	/// The same words without those of the user. It judges a word every dictionary has by its sentence alone: typed often,
	/// « manger » would win over « mangé » after « j’ai » as well.
	private let published: WordEngine
	/// The words cut in two that the user gave back, in lower case: they stay two.
	private var parted: Set<String> = []
	/// The words to draw, nil while the user does not want them.
	private let drawing: Drawn?
	private let letters: Letters
	private let user: UserWords
	private let elisions: Set<Units>
	private let strength: Strength
	private let writesFrench: Bool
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
		try user.load(lines.filter { !$0.hasPrefix(WordService.partedMark) }.map { $0 + "\n" }.joined())
		let every = try images.map(Vocabulary.init)
		elisions = try offered.reduce(into: []) { try $0.formUnion(rules.elisions($1)) }
		let letters = letters
		func judge(_ user: UserWords) throws -> WordEngine {
			try WordEngine(
				letters: letters, rules: rules, languages: every.filter { offered.contains($0.language) }, guards: every,
				neighbours: KeyNeighbours([]), user: user)
		}
		engine = try judge(user)
		published = try judge(UserWords(letters, rules))
		drawing = trees.isEmpty ? nil : Drawn(letters, trees: try trees.map(WordTree.init))
		self.strength = strength
		writesFrench = offered.contains("fr")
	}

	/// What the user's typing taught, to keep for the next time.
	public var learned: String { user.save() + parted.sorted().map { "\(WordService.partedMark)\($0)\n" }.joined() }

	/// Where the letters stand, in key widths.
	public func place(_ keys: [KeyNeighbours.Key]) {
		let neighbours = KeyNeighbours(keys)
		engine.neighbours = neighbours
		published.neighbours = neighbours
	}

	private func context(_ before: String) -> Context {
		Context(before: WordService.apart(before), elisions: elisions, letters: letters)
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
		return engine.suggest(context(before), strength, count: max).map { written($0.text, before) }
	}

	/// What the word that ends a text could have been, right or not.
	public func alternatives(_ before: String, max: Int) -> [String] {
		max > 0 ? engine.alternatives(context(before), count: max).map { written($0, before) } : []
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
		return drawing.find(trace, keys: keys, next: next, knows: engine.knows).map { written($0, before) }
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

	/// Who tells whether a word is right before what follows it.
	private func judge(_ typed: Units, _ next: Units?) -> WordEngine {
		guard next != nil, let lower = letters.toLower(typed), published.knows(lower), !user.isKept(lower) else { return engine }
		return published
	}

	/// What a finished word should have been, or nil.
	public func correct(_ before: String, next: Following = .open) -> String? {
		let context = context(before)
		// Nobody types « œ » by mistake.
		if WordService.isJoined(word(before)) { return unmixed(word(before)) }
		guard let next = told(next),
			let made = judge(context.typed, next).correct(context, next: next, strength, touches: touches(context.typed))
		else { return nil }
		// A word left before its end is not a longer way to write a shorter one.
		if made.text.utf16.count < context.typed.count {
			let start = letters.toLower(context.typed).map(letters.fold) ?? []
			let isBegun = engine.suggest(context, strength).contains {
				(letters.toLower(WordService.units($0.text)).map(letters.fold) ?? []).starts(with: start)
			}
			if isBegun { return nil }
		}
		return written(made.text, before)
	}

	/// What the word that ends a text should have been, now that the word after it is known; or nil.
	/// - Parameter typed: What the keys wrote there, which a correction may have changed since.
	public func correct(_ before: String, typed: String, next: Following) -> String? {
		guard !WordService.isJoined(typed), let next = told(next) else { return nil }
		let text = String(before.unicodeScalars.dropLast(word(before).unicodeScalars.count)) + typed
		let context = context(text)
		let touches = earlier.first { $0.word == context.typed }?.touches
		return judge(context.typed, next).correct(context, next: next, strength, touches: touches).map { written($0.text, text) }
	}

	/// The one word that a space cut in two at the end of a text, with the capital of its first part; or nil.
	/// - Parameters:
	///   - before: The text, both parts as the keys wrote them.
	///   - first: The first of them.
	func joined(_ before: String, first: String, next: Following) -> String? {
		guard !WordService.isJoined(before), let next = told(next) else { return nil }
		let context = context(before)
		// A word of the user alone, or one given back, is no half of another.
		let isWhole = [context.second, context.typed].compactMap(letters.toLower).contains {
			user.isKept($0) || (engine.knows($0) && !published.knows($0))
		}
		guard !isWhole, let made = published.join(context, next: next, strength) else { return nil }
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
	public func keep(_ word: String) { user.keep(WordService.units(word)) }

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
