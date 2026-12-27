// apps/ergoptia/src/ios/src/core/WordService.swift

import ErgoptiDictionary
import Foundation

/// The words the keyboard expects: which come next, which letter follows, and
/// what a finished word should have been. The decisions are those of the shared
/// engine; this remembers where the fingers fell on the word being typed.
public final class WordService {
	/// The longest word whose touches are kept.
	private static let longest = 40

	private let engine: WordEngine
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
	///   - offered: The languages the user writes.
	///   - learnedAfter: How many times a word is typed before it is offered.
	///   - learned: What `learned` gave the last time.
	public init(
		charset: String, rules: String, images: [WordFile], offered: Set<String>, strength: Strength, learnedAfter: Int,
		learned: String
	) throws {
		letters = try Letters(charset)
		let rules = try Rules(rules)
		user = try UserWords(letters, rules)
		user.setMinTimes(learnedAfter)
		try user.load(learned)
		let every = try images.map(Vocabulary.init)
		elisions = try offered.reduce(into: []) { try $0.formUnion(rules.elisions($1)) }
		engine = try WordEngine(
			letters: letters, rules: rules, languages: every.filter { offered.contains($0.language) }, guards: every,
			neighbours: KeyNeighbours([]), user: user)
		self.strength = strength
		writesFrench = offered.contains("fr")
	}

	/// What the user's typing taught, to keep for the next time.
	public var learned: String { user.save() }

	/// Where the letters stand, in key widths.
	public func place(_ keys: [KeyNeighbours.Key]) { engine.neighbours = KeyNeighbours(keys) }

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

	/// What a finished word should have been, or nil.
	public func correct(_ before: String) -> String? {
		let context = context(before)
		// Nobody types « œ » by mistake.
		if WordService.isJoined(word(before)) { return unmixed(word(before)) }
		guard let made = engine.correct(context, strength, touches: touches(context.typed)) else { return nil }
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
	public func correct(_ before: String, typed: String, next: String) -> String? {
		guard !WordService.isJoined(typed), let next = letters.toLower(WordService.units(WordService.apart(next))),
			engine.knows(next)
		else { return nil }
		let text = String(before.unicodeScalars.dropLast(word(before).unicodeScalars.count)) + typed
		let context = context(text)
		let touches = earlier.first { $0.word == context.typed }?.touches
		return engine.correct(context, next: next, strength, touches: touches).map { written($0.text, text) }
	}

	private static func isJoined(_ word: String) -> Bool { word.contains { $0 == "œ" || $0 == "Œ" } }

	/// « œ » stands before u or i in French words: « cœru » can only be « cœur ». Nil when nothing is out of order.
	private func unmixed(_ word: String) -> String? {
		func isKnown(_ word: String) -> Bool { letters.toLower(WordService.units(WordService.apart(word))).map(engine.knows) ?? false }
		var signs = Array(word)
		guard writesFrench, !isKnown(word), let i = signs.firstIndex(where: { $0 == "œ" || $0 == "Œ" }), i + 2 < signs.count,
			"uiUI".contains(signs[i + 2])
		else { return nil }
		signs.swapAt(i + 1, i + 2)
		return isKnown(String(signs)) ? String(signs) : nil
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
