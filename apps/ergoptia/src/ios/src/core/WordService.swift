// apps/ergoptia/src/ios/src/core/WordService.swift

import ErgoptiDictionary
import Foundation

/// The words the keyboard expects: which come next, which letter follows, and
/// what a finished word should have been. The decisions are those of the shared
/// engine; Fingers.swift remembers where the fingers fell on the word being typed.
public final class WordService {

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

	/// What the user asked of each language, by its code.
	public struct Manners: Sendable {
		/// The country each one is written for, in lower case.
		public var countries: [String: String] = [:]
		/// Those whose mistakes are only offered to be corrected.
		public var unfixed = Set<String>()
		/// The words never to write by itself, one per line as never_suggested.txt has them.
		public var coarse: [String: String] = [:]
		/// What a dot shortens before a name, which has its capital although no sentence starts.
		public var titles: [String] = []
		/// The signs that open a sentence with no space before its first letter.
		public var openings = ""

		public init() {}

		/// The choices of the user.
		/// - Parameters:
		///   - languages: Those the keyboard has words of.
		///   - phone: The languages of the phone, as iOS lists them: « en-GB ».
		///   - text: Reads a file that the keyboard carries.
		public init(_ settings: Settings, languages: [String], phone: [String], text: (String) throws -> String) throws {
			countries = Dictionary(uniqueKeysWithValues: languages.map { ($0, Region.country(of: $0, settings, phone: phone)) })
			unfixed = Set(languages.filter { !settings.flag("wordsFix_\($0)") })
			if settings.flag("wordsMild") {
				for language in languages { coarse[language] = try text("words/never_\(language).txt") }
			}
			let typing = try JSONDecoder().decode(Typing.self, from: Data(text("typing.json").utf8))
			(titles, openings) = (typing.titles, typing.openings)
		}

		/// What typing.json holds that this keyboard reads.
		private struct Typing: Decodable {
			let titles: [String]
			let openings: String
		}
	}

	/// What stands before two words that the user parted again, in the text of `learned`.
	private static let partedMark = "parted\t"

	/// What stands before a word never to offer again, in the same text.
	private static let bannedMark = "banned\t"

	/// What stands before the day a word was typed last, in the same text.
	private static let dayMark = "day\t"

	private let engine: WordEngine
	/// The day each learned word was typed last.
	private var days: [String: Int] = [:]
	/// The words by the keys of several letters. It takes nothing until a key asks it.
	let search: KeySearch
	/// The words that the user asked never to see again, in lower case.
	private var banned: Set<String> = []
	/// The words cut in two that the user gave back, in lower case: they stay two.
	private var parted: Set<String> = []
	/// The words drawn over the keys and written by hand.
	private let drawing: Drawn
	/// Whether the user draws words.
	let draws: Bool
	private let letters: Letters
	private let user: UserWords
	private let signs: Context.Signs
	private let strength: Strength
	/// Whether French is among the languages the user writes.
	let writesFrench: Bool
	/// How many languages the user writes.
	private let count: Int
	private let unfixed: Set<String>
	private let regions: [Region]
	private let spacing: AutomaticSpace.Spacing
	/// The capitals of a text in these languages.
	let capitals: Capitals
	private var fingers = Fingers()

	/// - Parameters:
	///   - charset: The content of charset.txt.
	///   - rules: The content of context.toml.
	///   - images: Every vocabulary the app carries; a language that is off still says which words exist.
	///   - trees: The words of the languages the user writes, to draw them or write them by hand.
	///   - draws: Whether they are drawn over the keys.
	///   - offered: The languages the user writes.
	///   - grammar: Whether the words are made to agree: « tu a fait » is « tu as fait ».
	///   - learnedAfter: How many times a word is typed before it is offered.
	///   - learned: What `learned` gave the last time.
	///   - manners: What the user asked of each language.
	public init(
		charset: String, rules: String, images: [WordFile], trees: [(language: String, file: WordFile)] = [], draws: Bool = false, offered: Set<String>, strength: Strength,
		grammar: Bool,
		learnedAfter: Int, learned: String, manners: Manners = Manners()
	) throws {
		letters = try Letters(charset)
		let rules = try Rules(rules)
		user = try UserWords(letters, rules)
		user.setMinTimes(learnedAfter)
		let every = try images.map(Vocabulary.init)
		signs = try rules.signs(offered)
		let languages = every.filter { offered.contains($0.language) }
		search = try KeySearch(letters: letters, rules: rules, languages: languages, user: user)
		engine = try WordEngine(
			letters: letters, rules: rules, languages: languages, guards: every,
			neighbours: KeyNeighbours([]), user: user)
		engine.grammar = grammar
		drawing = try Drawn(
			letters, trees: try trees.map { try WordTree($0.file) },
			elisions: try trees.map { try rules.list("languages.\($0.language).elisions") })
		self.draws = draws
		self.strength = strength
		engine.setCoarse(manners.coarse.filter { offered.contains($0.key) }.mapValues { text in
			Set(text.split(separator: "\n").filter { !$0.hasPrefix("#") }.map(WordService.units))
		})
		count = offered.count
		unfixed = manners.unfixed.intersection(offered)
		regions = try offered.sorted().compactMap { try Region($0, country: manners.countries[$0] ?? "", rules) }
		writesFrench = offered.contains("fr")
		spacing = !writesFrench ? .none : manners.countries["fr"] == Region.canada ? .canadian : .french
		capitals = Capitals(
			shortened: signs.shortened.map { String(decoding: $0, as: UTF16.self) }, titles: manners.titles, openings: manners.openings)
		try remember(learned)
	}

	/// Takes what `learned` gave the last time. A damaged text is refused whole: half of it would then be all that is kept.
	public func remember(_ learned: String) throws {
		do { try take(learned) } catch {
			user.clear()
			(parted, banned, days) = ([], [], [:])
			throw error
		}
	}

	private func take(_ learned: String) throws {
		let lines = learned.split(separator: "\n")
		func marked(_ mark: String) -> Set<String> { Set(lines.filter { $0.hasPrefix(mark) }.map { String($0.dropFirst(mark.count)) }) }
		var days: [String: Int] = [:]
		for line in lines where line.hasPrefix(WordService.dayMark) {
			let fields = line.split(separator: "\t")
			guard fields.count == 3, let day = Int(fields[1]) else { throw KeyboardDataError("learned words: malformed day") }
			days[String(fields[2])] = day
		}
		let marks = [WordService.partedMark, WordService.bannedMark, WordService.dayMark]
		do { try user.load(lines.filter { line in !marks.contains(where: line.hasPrefix) }.map { $0 + "\n" }.joined()) } catch {
			user.clear()
			throw error
		}
		(parted, banned, self.days) = (marked(WordService.partedMark), Set(marked(WordService.bannedMark).map(LearnedFile.key)), days)
	}

	/// What the user's typing taught, to keep for the next time.
	public var learned: String {
		user.save() + parted.sorted().map { "\(WordService.partedMark)\($0)\n" }.joined()
			+ banned.sorted().map { "\(WordService.bannedMark)\($0)\n" }.joined()
			+ words.compactMap { word in days[word].map { "\(WordService.dayMark)\($0)\t\(word)\n" } }.joined()
	}

	/// Never offers a word again, and forgets that it was learned. It may still be typed.
	public func ban(_ word: String) {
		forget(word)
		banned.insert(LearnedFile.key(word))
	}

	private func isAllowed(_ word: String) -> Bool { banned.isEmpty || !banned.contains(LearnedFile.key(word)) }

	/// The first words that may be offered, among more than asked: a word sent away leaves its place to the next one.
	private func allowed(_ words: [String], _ max: Int) -> [String] { Array(words.lazy.filter(isAllowed).prefix(max)) }
	private var spare: Int { min(banned.count, WordService.mostSpare) }
	private static let mostSpare = 6

	/// Where the letters stand, in key widths.
	public func place(_ keys: [KeyNeighbours.Key]) { engine.neighbours = KeyNeighbours(keys) }

	private func context(_ before: String) -> Context {
		Context(before: before, signs: signs, letters: letters)
	}

	private static func units(_ text: some StringProtocol) -> Units { Units(text.utf16) }

	/// The word being typed at the end of a text, without « l’ » or « qu’ ».
	public func word(_ before: String) -> String {
		String(before.unicodeScalars.suffix(context(before).typed.count))
	}

	/// The language of the sentence that ends a text, for who writes several; nil when nothing tells it.
	public func language(_ before: String) -> String? { count > 1 ? engine.language(of: context(before)) : nil }

	public func startsSentence(_ before: String) -> Bool { context(before).startsSentence }

	/// Whether a word offered after this text takes a capital.
	func takesCapital(_ before: String) -> Bool { context(before).takesCapital }

	// ======= Languages =======

	/// Whether mistakes are corrected in the language of a text, and not only offered to be.
	func fixes(_ before: String) -> Bool {
		// Each key asks: the sentence is only read for whoever left a language out.
		unfixed.isEmpty || !(language(before).map(unfixed.contains) ?? false)
	}

	/// How a text parts its signs from the words: as French does, unless its last words are plainly in another language.
	func spacing(of before: String) -> AutomaticSpace.Spacing { engine.isForeign("fr", context(before)) ? .none : spacing }

	/// Whether a word is written here as one of this language: « color » is Spanish too.
	private func isWritten(_ language: String, _ word: String, _ before: String) -> Bool {
		guard let known = letters.toLower(WordService.units(word)).map(engine.languages(of:)) else { return false }
		return known == [language] || (known.contains(language) && language == self.language(before))
	}

	/// The likeliest words: the next one after a space, else the ends of the one being typed.
	public func suggest(_ before: String, max: Int) -> [String] {
		guard max > 0 else { return [] }
		return allowed(engine.suggest(context(before), strength, count: max + spare).map { written($0.text, before) }, max)
	}

	/// The words that keys of several letters may have meant at the end of a text.
	func meant(_ before: String, count: Int) -> [KeySearch.Found] {
		search.words(context(before), count: count + spare).map { $0.written(written($0.text, before)) }.filter { isAllowed($0.text) }
			.prefix(count).map { $0 }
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

	/// The words a finger drew over the keys, the likeliest first, in the text that stands before them.
	/// - Parameters:
	///   - keys: The middle of the key that writes each letter, in the unit of the trace: the width of a key.
	///   - names: Those of the contacts.
	func drawn(
		_ trace: [SIMD2<Float>], keys: [String: SIMD2<Float>], after before: String, names: [String]
	) throws -> [String] {
		guard draws, trace.count > 1 else { return [] }
		try drawing.own(user.all(), names)
		return drawing.find(trace, keys: keys, next: expected(before), knows: engine.knows).map { written($0, before) }.filter(isAllowed)
	}

	/// The words expected most after a text, in small letters, each with its score.
	private func expected(_ before: String) -> [Units: Int] {
		var next: [Units: Int] = [:]
		for word in engine.suggest(context(before), strength, count: Drawn.expected) {
			if let lower = letters.toLower(WordService.units(word.text)) { next[lower] = word.score }
		}
		return next
	}

	/// The words that ink may be now.
	/// - Parameter names: Those of the contacts.
	func ink(names: [String]) throws -> InkWords {
		try drawing.own(user.all(), names)
		return drawing.ink
	}

	/// The words that one written by hand may be, the likeliest first, in the text that stands before it. The capitals of the
	/// pen are those that are wanted; without any, a name takes its own.
	func inked(_ readings: [InkReading], after before: String) -> [String] {
		drawing.order(readings, certain: WordEngine.certainScore) { expected(before + $0) }.map {
			written($0.text == $0.word ? drawing.written($0.word) ?? $0.text : $0.text, before)
		}
	}

	/// What follows a word, as the engine is told it; nil when it is a word that no language has.
	private func told(_ next: Following) -> Units?? {
		switch next {
		case .open: return .some(nil)
		case .end: return Context.start
		case .cut: return Context.break
		case .word(let word):
			guard let lower = letters.toLower(WordService.units(word)), engine.knows(lower) else { return nil }
			return lower
		}
	}

	/// What a finished word should have been, or nil.
	public func correct(_ before: String, next: Following = .open) -> String? {
		// Nobody types « œ » by mistake.
		if WordService.isJoined(word(before)) { return unmixed(word(before)) }
		let typed = context(before).typed
		let fell = fingers.fell(typed)
		let context = context(WordService.ending(before, typed, with: fell.meant(typed)))
		guard let next = told(next),
			let made = engine.correct(context, next: next, strength, touches: fell.touches, strays: fell.strays)
		else { return nil }
		// A word left before its end is not a longer way to write a shorter one; the comma given back is no letter of it.
		if made.text.utf16.count - (made.text.hasSuffix(",") ? 1 : 0) < context.typed.count,
			let start = letters.toLower(context.typed).map(letters.fold),
			engine.suggest(context, strength).contains(where: {
				letters.toLower(WordService.units($0.text)).map(letters.fold)?.starts(with: start) == true
			})
		{ return nil }
		let text = written(made.text, before)
		return isAllowed(text) ? text : nil
	}

	/// A text with other letters at its end.
	private static func ending(_ text: String, _ typed: Units, with meant: Units) -> String {
		meant == typed ? text : String(decoding: Array(text.utf16.dropLast(typed.count)) + meant, as: UTF16.self)
	}

	/// What the word that ends a text should have been, now that the word after it is known; or nil.
	/// - Parameters:
	///   - typed: What the keys wrote there, which a correction may have changed since.
	///   - beyond: The word after the next one, for a word left as it was typed.
	public func correct(_ before: String, typed: String, next: Following, beyond: Following = .open) -> String? {
		guard !WordService.isJoined(typed), let next = told(next), next != nil else { return nil }
		let text = String(before.unicodeScalars.dropLast(word(before).unicodeScalars.count)) + typed
		let last = context(text).typed
		let fell = fingers.fellBefore(last)
		let context = context(WordService.ending(text, last, with: fell.meant(last)))
		return engine.correct(
			context, next: next, beyond: told(beyond) ?? nil, strength, touches: fell.touches, strays: fell.strays
		).map { written($0.text, text) }
	}

	/// What letters should have been when a finger missed one of them for the sign or the digit beside it, « ;e » for « Je »;
	/// or nil.
	/// - Parameters:
	///   - before: The text up to the last space.
	///   - typed: What the keys wrote since.
	func mended(_ before: String, typed: String, next: Following) -> String? {
		guard !WordService.isJoined(typed), let next = told(next) else { return nil }
		let letters = WordService.units(typed)
		let touches = fingers.fell(letters).touches ?? fingers.fellBefore(letters).touches
		return engine.mend(before + typed, next: next, strength, touches: touches)
			.map { written($0.text, before + typed) }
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

	/// The word that the last two of a text make when they are one, « some thing », or that a hyphen joins, « porte
	/// monnaie »; or nil. A short one is an accident: « a way » is not « away ».
	/// - Parameter isHyphened: Whether a hyphen joins two words in lower case.
	func whole(_ before: String, isHyphened: (String, String) -> Bool) -> (word: String, parts: String)? {
		let parts = before.split(omittingEmptySubsequences: false, whereSeparator: \.isWhitespace).suffix(2)
		guard parts.count == 2, let start = parts.first, let end = parts.last,
			parts.allSatisfy({ !$0.isEmpty && $0.unicodeScalars.allSatisfy(\.isLetter) }), before.hasSuffix(start + " " + end)
		else { return nil }
		let both = String(start + " " + end)
		if isHyphened(start.lowercased(), end.lowercased()) { return ("\(start)-\(end.lowercased())", both) }
		guard let one = letters.toLower(WordService.units(String(start) + end)), one.count >= Tuning.Predictor.wholeLeast,
			engine.isListed(one)
		else { return nil }
		let shape = letters.shape(WordService.units(start))
		return (written(String(decoding: letters.write(one, shape), as: UTF16.self), before), both)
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
		letters.toLower(WordService.units(word)).map(engine.knows) ?? false
	}

	/// How likely a word is without its sentence, 0 when it does not exist.
	func likely(_ word: String) -> Int { letters.toLower(WordService.units(word)).map(engine.likely) ?? 0 }

	/// Whether two words differ by their accents alone.
	func isSameButAccents(_ a: String, _ b: String) -> Bool {
		guard let a = letters.toLower(WordService.units(a)), let b = letters.toLower(WordService.units(b)) else { return false }
		return letters.fold(a) == letters.fold(b)
	}

	/// A word as it is written: « cœur » in French, as the country of the user has it, and with the apostrophe the user types.
	private func written(_ word: String, _ before: String) -> String {
		var text = word
		if writesFrench {
			for (apart, joined) in [("oeu", "œu"), ("Oeu", "Œu"), ("oeil", "œil"), ("Oeil", "Œil")] {
				text = text.replacing(apart, with: joined)
			}
		}
		for region in regions {
			text = WordService.pieces(text).map { isWritten(region.language, $0, before) ? region.write($0, letters) : $0 }.joined()
		}
		return before.contains("'") && !before.contains("’") ? text.replacing("’", with: "'") : text
	}

	/// The words of a text, and the spaces and commas beside them: « the center » lost its space, « color, » its comma.
	private static func pieces(_ text: String) -> [String] {
		text.reduce(into: [""]) { pieces, sign in
			if sign == " " || sign == "," { pieces += [String(sign), ""] } else { pieces[pieces.count - 1].append(sign) }
		}
	}

	// ======= Learning =======

	/// Remembers the word that ends a text.
	public func learn(_ before: String) {
		let context = context(before)
		if context.typed.isEmpty { return }
		user.learn(context, context.typed)
		if let word = letters.toLower(context.typed) { days[String(decoding: word, as: UTF16.self)] = LearnedWord.day() }
	}

	/// The user took back the correction of a word.
	public func keep(_ word: String) {
		banned.remove(LearnedFile.key(word))
		user.keep(WordService.units(word))
	}

	/// Whether a word may be learned: made of letters, and not too long.
	func takes(_ word: String) -> Bool { user.takes(WordService.units(word)) }

	public var words: [String] { user.all() }

	/// What the app shows of them, and the words never offered.
	public var known: (words: [LearnedWord], banned: [String]) {
		(
			user.known().map { LearnedWord(word: $0.word, times: $0.times, last: $0.last, day: days[$0.word], isKept: $0.isKept) },
			banned.sorted()
		)
	}

	/// Does what the user asked in the app, in the order it was asked.
	public func fulfil(_ wishes: [String: Wish]) {
		for (word, wish) in wishes.sorted(by: { ($0.value.date, $0.key) < ($1.value.date, $1.key) }) {
			banned.remove(LearnedFile.key(word))
			switch wish.state {
			case .known(let times, let isKept):
				user.restore(WordService.units(word), times: times, isKept: isKept)
				days[word] = LearnedWord.day(wish.date)
			case .forgotten: forget(word)
			case .banned: ban(word)
			}
		}
	}

	public func forget(_ word: String) { user.forget(WordService.units(word)) }

	// ======= Where the fingers fell =======

	/// A letter was typed by a finger that fell there, in key widths.
	public func touch(_ letter: String, x: Float, y: Float) {
		letter.utf16.count == 1 ? fingers.touch(letter.utf16.first!, x: x, y: y) : fingers.lift()
	}

	/// The last letter was erased, by a finger that fell there when it was near the edge of Backspace.
	public func erase(edge: (x: Float, y: Float)? = nil) { fingers.erase(edge: edge) }

	/// Shift was tapped by a finger that fell there, near its edge: a second tap at once says that it was meant.
	public func slip(x: Float, y: Float) { fingers.slip(x: x, y: y) }

	/// The next letters begin another word.
	public func lift() { fingers.lift() }
}
