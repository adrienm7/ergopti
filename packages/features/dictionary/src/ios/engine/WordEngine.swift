// packages/features/dictionary/src/ios/engine/WordEngine.swift

import Foundation

/// Predicts, completes and corrects words from the ones before them. One
/// ranking serves the three: the score of a word in its context, minus what the
/// mistakes between it and the typed letters cost. Replays the recorded cases
/// of the Java engine. Not to be asked from two threads at once.
public final class WordEngine {
	/// Why a word was corrected.
	public enum Kind: String {
		case accent, edit, split
	}

	/// A word to offer.
	public struct Suggestion {
		public let text: String
		public let score: Int
	}

	/// What replaces a typed word.
	public struct Correction {
		public let text: String
		public let kind: Kind
	}

	private struct Costs {
		let neighbour, doubled, swapped, missing, other, unfinished, apostrophe, touchSquare: Int
		/// What two mistakes cost besides each of them, before the next word is known and after.
		let added, second, secondBefore: Int

		init(_ rules: Rules) throws {
			func cost(_ name: String) throws -> Int { try rules.number("correction.cost_\(name)") }
			neighbour = try cost("neighbour")
			doubled = try cost("doubled")
			swapped = try cost("swapped")
			missing = try cost("missing")
			other = try cost("other")
			unfinished = try cost("unfinished")
			apostrophe = try cost("apostrophe")
			touchSquare = try cost("touch_square")
			added = try cost("added")
			second = try cost("second")
			secondBefore = try cost("second_before")
		}
	}

	/// What two words typed without their space need.
	private struct Parting {
		/// What the missing space costs.
		let cost: Int
		/// The least each of the two words scores alone.
		let least: Int

		init(_ rules: Rules, _ group: String) throws {
			cost = try rules.number("\(group).cost_space")
			least = try rules.number("\(group).min_part_score")
		}
	}

	private static let certainScore = 90
	private static let topWords = 30
	private static let baseLetters = Units("abcdefghijklmnopqrstuvwxyz".utf16)
	/// The longest start whose next letters are kept once counted.
	private static let keptStart = 2
	private static let space: Units = [0x20]
	private static let vowels = Set("aeiouy".utf8)
	private static let possessive: UInt16 = 0x73
	/// The word lists write « coeur »: « cœur » is the same word, better written.
	private static let apart: [UInt16: Units] = [0x153: Units("oe".utf16), 0xE6: Units("ae".utf16)]

	private let letters: Letters
	private let languages: [Vocabulary]
	private let guards: [Vocabulary]
	private let user: UserWords
	/// Names left out of the word data because its authors overuse them: known, never offered.
	private let names: Set<Units>
	/// The likelihood each score stands for.
	private let likelihood = (0...certainScore).map { pow(10, Double($0 - certainScore) / 10) }
	private var afterStart: [String: [Units: [Double]]] = [:]
	/// Where the letters are; to change with the layout or its shape.
	public var neighbours: KeyNeighbours

	private let homophones: Homophones
	/// The letters of the folded words of each language, made the first time a word is far from every other.
	private var signatures: [String: [UInt32]] = [:]

	private let costs: Costs
	private let parting: Parting
	/// The same, by language, when nothing else explains the letters.
	private let glued: [String: Parting]
	private let step, detected, maxForeign, unknown, minLengthMistake: Int
	private let gain, newWordScore, pairScore: Int
	private let minPartLength, minWordLength, minLengthAccent: Int
	/// From how many letters two mistakes are looked for.
	private let minLengthTwo: Int
	private let foreignAccent, seldomBare, usual, homophoneAhead: Int
	private let minScore, minScoreFar, minScoreFarBefore: Int
	/// The same as seldomBare for a short word that no next one explains yet, in the languages that have it.
	private let seldomBrief: [String: Int]
	/// From how many letters a word with a capital inside a sentence is corrected; nil when only names have one.
	private let capitalNouns: Int?
	private let offeredScore, accentMargin, accentBriefMargin: [Strength: Int]
	private let margin, marginReal, marginMixed, marginHomophone, marginFar, marginBrief, marginBriefAlone: [Strength: Int]
	/// How many words a bar shows.
	public let offered: Int

	/// - Parameters:
	///   - languages: The languages words are offered in.
	///   - guards: Every language typed: a word of one of them is never corrected.
	public init(
		letters: Letters, rules: Rules, languages: [Vocabulary], guards: [Vocabulary], neighbours: KeyNeighbours,
		user: UserWords
	) throws {
		self.letters = letters
		self.languages = languages
		self.guards = guards
		self.neighbours = neighbours
		self.user = user
		let known = try guards.flatMap {
			try rules.list("languages.\($0.language).stock_names") + rules.texts("languages.\($0.language).abbreviations")
		}
		names = Set((try known + rules.list("correction.abbreviations")).map { Units($0.utf16) })
		homophones = try Homophones(rules, languages)
		costs = try Costs(rules)
		step = try rules.number("ranking.fallback_cost")
		detected = try rules.number("detection.words")
		maxForeign = try rules.number("detection.max_cost")
		unknown = try rules.number("detection.unknown")
		offered = try rules.number("suggestion.count")
		offeredScore = try rules.strengths("suggestion.min_score")
		minLengthMistake = try rules.number("suggestion.min_length_mistake")
		gain = try rules.number("learning.gain")
		newWordScore = try rules.number("learning.new_word_score")
		pairScore = try rules.number("learning.pair_score")
		minPartLength = try rules.number("correction.min_part_length")
		parting = try Parting(rules, "correction")
		glued = Dictionary(uniqueKeysWithValues: try languages.map {
			($0.language, try Parting(rules, "languages.\($0.language).glued"))
		})
		minWordLength = try rules.number("correction.min_word_length")
		minLengthAccent = try rules.number("correction.min_length_accent")
		foreignAccent = try rules.number("correction.accent_foreign")
		seldomBare = try rules.number("correction.accent_seldom")
		minLengthTwo = try rules.number("correction.min_length_two")
		usual = try rules.number("correction.accent_usual")
		homophoneAhead = try rules.number("correction.homophone_ahead")
		minScore = try rules.number("correction.min_score")
		minScoreFar = try rules.number("correction.min_score_far")
		minScoreFarBefore = try rules.number("correction.min_score_far_before")
		seldomBrief = try languages.reduce(into: [:]) {
			$0[$1.language] = try rules.numberIfAny("languages.\($1.language).accent_seldom_brief")
		}
		capitalNouns = try languages.compactMap { try rules.numberIfAny("languages.\($0.language).capital_nouns") }.max()
		margin = try rules.strengths("correction.margin")
		marginReal = try rules.strengths("correction.margin_real")
		marginMixed = try rules.strengths("correction.margin_mixed")
		marginHomophone = try rules.strengths("correction.margin_homophone")
		marginFar = try rules.strengths("correction.margin_far")
		marginBrief = try rules.strengths("correction.margin_brief")
		marginBriefAlone = try rules.strengths("correction.margin_brief_alone")
		accentBriefMargin = try rules.strengths("correction.accent_before_margin")
		accentMargin = try rules.strengths("correction.accent_margin")
	}

	private static func text(_ word: Units) -> String { String(decoding: word, as: UTF16.self) }

	// ======= Ranking =======

	/// The words before, in one language, looked up once per question.
	private struct Place {
		let vocabulary: Vocabulary
		let pair: Vocabulary.Followers?
		let triple: Vocabulary.Followers?
		let learnedAfter: [Units: Int]
		/// What a word loses for not being named by the longer contexts.
		let lost: Int
		/// What a word loses when the text is in another language.
		let foreign: Int
		/// The word that follows, when it is known, and its score after any word.
		let next: (word: Int, anywhere: Int)?

		/// How much likelier the next word is after this one than anywhere.
		func leadsOn(_ word: Units) -> Int {
			guard let next, let named = vocabulary.after(word)?.score(of: next.word) else { return 0 }
			return max(0, named - next.anywhere)
		}

		/// The words the context names, best first, those of the two words before last.
		var named: [Int] { (pair?.words ?? []) + (triple?.words ?? []) }
	}

	private func place(
		_ vocabulary: Vocabulary, _ context: Context, _ learnedAfter: [Units: Int], next: Units? = nil
	) -> Place {
		let triple = vocabulary.after(context.first, context.second)
		return Place(
			vocabulary: vocabulary, pair: vocabulary.after(context.second), triple: triple, learnedAfter: learnedAfter,
			lost: triple == nil ? 0 : step, foreign: languages.count < 2 ? 0 : behind(vocabulary, context),
			next: next.flatMap(vocabulary.place).map { ($0, vocabulary.alone($0) - step) }
		)
	}

	/// The place of a context in every language words are offered in.
	private func places(_ context: Context, _ learnedAfter: [Units: Int], next: Units? = nil) -> [Place] {
		languages.map { place($0, context, learnedAfter, next: next) }
	}

	private func withoutContext(_ place: Place, _ alone: Int) -> Int { alone - step - place.lost - place.foreign }

	private func score(_ place: Place, _ word: Int) -> Int {
		var best = withoutContext(place, place.vocabulary.alone(word))
		if let named = place.triple?.score(of: word) { best = max(best, named - place.foreign) }
		if let named = place.pair?.score(of: word) { best = max(best, named - place.lost - place.foreign) }
		let text = place.vocabulary.word(word)
		if let extra = user.extra(of: text) { best += gain + extra }
		return withPair(place.learnedAfter[text], best) + place.leadsOn(text)
	}

	/// How much less the last words look like this language than like the likeliest one.
	private func behind(_ vocabulary: Vocabulary, _ context: Context) -> Int {
		let words = context.earlier.suffix(detected)
		func total(_ language: Vocabulary) -> Int {
			words.reduce(0) { $0 + max(unknown, language.place(of: $1).map(language.alone) ?? unknown) }
		}
		return min(maxForeign, languages.map(total).max()! - total(vocabulary))
	}

	/// A pair the user types often is likely, whatever the word data say.
	private func withPair(_ paired: Int?, _ score: Int) -> Int { paired.map { max(score, pairScore + $0) } ?? score }

	// ======= Suggestions =======

	private struct Offers {
		private var best: [Units: (shown: Units, score: Int)] = [:]

		mutating func add(_ word: Units, _ shown: Units, _ score: Int) {
			if let known = best[word], known.score >= score { return }
			best[word] = (shown, score)
		}

		mutating func remove(_ word: Units) { best.removeValue(forKey: word) }

		func ranked() -> [(shown: Units, score: Int)] {
			best.sorted {
				$0.value.score != $1.value.score
					? $0.value.score > $1.value.score : $0.key.lexicographicallyPrecedes($1.key)
			}.map(\.value)
		}
	}

	/// The words to offer, best first: the next word after a space, else the
	/// endings of the typed letters, a mistake among them forgiven.
	/// - Parameter count: The most words wanted, for instance for an opened list; as many as a bar shows when nil.
	public func suggest(_ context: Context, _ strength: Strength, count: Int? = nil) -> [Suggestion] {
		let count = count ?? offered
		precondition(count >= 1, "suggestions wanted: \(count)")
		var shape = letters.shape(context.typed)
		guard let typed = letters.toLower(context.typed), shape != .mixed else { return [] }
		var offers = Offers()
		let learnedAfter = user.after(context.second)
		let places = places(context, learnedAfter)
		for place in places {
			if typed.isEmpty { offerNext(place, &offers) } else { offerEndings(place, typed, count, &offers) }
		}
		offerLearned(places, learnedAfter, typed, &offers)
		offers.remove(typed)
		if typed.isEmpty, context.startsSentence { shape = .title }
		return offers.ranked().prefix(count).prefix { $0.score >= offeredScore[strength]! }.map {
			Suggestion(text: WordEngine.text(letters.write($0.shown, shape)), score: $0.score)
		}
	}

	private func offer(_ place: Place, _ word: Int, _ cost: Int, _ offers: inout Offers) {
		offers.add(place.vocabulary.word(word), place.vocabulary.shown(word), score(place, word) - cost)
	}

	private func offerNext(_ place: Place, _ offers: inout Offers) {
		for word in place.named { offer(place, word, 0, &offers) }
		for word in 0..<min(WordEngine.topWords, place.vocabulary.predictedCount) { offer(place, word, 0, &offers) }
	}

	/// The words the context names, with their folded spelling.
	private func folded(_ place: Place) -> [(word: Int, fold: [UInt8])] {
		place.named.map { ($0, letters.fold(place.vocabulary.word($0))) }
	}

	private func offerEndings(_ place: Place, _ typed: Units, _ count: Int, _ offers: inout Offers) {
		let plain = letters.fold(typed)
		if plain.isEmpty { return }
		let vocabulary = place.vocabulary
		let named = folded(place)
		for (word, fold) in named where fold.starts(with: plain) && keepsAccents(typed, vocabulary, word) {
			offer(place, word, 0, &offers)
		}
		// One more than wanted: the typed word itself is not offered.
		var best: [(word: Int, alone: Int)] = []
		func comesBefore(_ word: Int, _ alone: Int, _ other: (word: Int, alone: Int)) -> Bool {
			alone != other.alone ? alone > other.alone : vocabulary.isBefore(word, other.word)
		}
		for i in vocabulary.folds(startingWith: plain) {
			let alone = vocabulary.aloneAtFold(i)
			let word = vocabulary.placeAtFold(i)
			if best.count > count, !comesBefore(word, alone, best[count]) { continue }
			if !keepsAccents(typed, vocabulary, word) { continue }
			best.insert((word, alone), at: best.firstIndex { comesBefore(word, alone, $0) } ?? best.count)
			if best.count > count + 1 { best.removeLast() }
		}
		for (word, _) in best { offer(place, word, 0, &offers) }
		if typed.count >= minLengthMistake { offerMistaken(place, named, plain, &offers) }
	}

	/// For each spelling a mistake away, the one word most likely to start so.
	private func offerMistaken(
		_ place: Place, _ named: [(word: Int, fold: [UInt8])], _ plain: [UInt8], _ offers: inout Offers
	) {
		var variants: [Units: Int] = [:]
		let typed = plain.map(UInt16.init)
		collectEdits(typed, WordEngine.baseLetters, nil) { word, cost in
			variants[word] = min(variants[word] ?? cost, cost)
		}
		variants.removeValue(forKey: typed)
		let vocabulary = place.vocabulary
		for (variant, cost) in variants where !variant.isEmpty {
			let prefix = variant.map { UInt8($0) }
			let range = vocabulary.folds(startingWith: prefix)
			if let first = range.first {
				var best = first
				var highest = vocabulary.aloneAtFold(first)
				for i in range where vocabulary.aloneAtFold(i) > highest {
					highest = vocabulary.aloneAtFold(i)
					best = i
				}
				offer(place, vocabulary.placeAtFold(best), cost, &offers)
			}
			for (word, fold) in named where fold.starts(with: prefix) { offer(place, word, cost, &offers) }
		}
	}

	/// An accent typed on purpose is kept; one left out is forgiven.
	private func keepsAccents(_ typed: Units, _ word: Units) -> Bool {
		for (asked, given) in zip(typed, word) where asked != given {
			if letters.isAccented(asked) { return false }
			if !letters.sameBase(asked, given) { return true }
		}
		return true
	}

	/// The same for a word of a vocabulary, read only when an accent was typed: nothing else can refuse it.
	private func keepsAccents(_ typed: Units, _ vocabulary: Vocabulary, _ word: Int) -> Bool {
		!typed.contains(where: letters.isAccented) || keepsAccents(typed, vocabulary.word(word))
	}

	private func offerLearned(_ places: [Place], _ learnedAfter: [Units: Int], _ typed: Units, _ offers: inout Offers) {
		var found = Set(learnedAfter.keys)
		if !typed.isEmpty {
			let plain = letters.fold(typed)
			found = found.filter { letters.fold($0).starts(with: plain) }.union(user.startingWith(plain).keys)
		}
		for word in found {
			var isListed = false
			for place in places {
				guard let known = place.vocabulary.place(of: word) else { continue }
				isListed = true
				offer(place, known, 0, &offers)
			}
			if !isListed, let extra = user.extra(of: word) {
				offers.add(word, word, withPair(learnedAfter[word], newWordScore + extra))
			}
		}
	}

	// ======= Next letter =======

	/// How likely each letter is to come next, for key areas that follow it: the
	/// shares add up to one. Empty when the typed letters start no word.
	public func nextLetters(_ context: Context) -> [UInt16: Float] {
		guard let typed = letters.toLower(context.typed) else { return [:] }
		let plain = letters.fold(typed)
		var byLetter = [Double](repeating: 0, count: letters.all.count)
		for place in places(context, user.after(context.second)) {
			let lost = likelihood(of: WordEngine.certainScore + withoutContext(place, 0))
			for (i, share) in lettersAfter(place.vocabulary, typed, plain).enumerated() { byLetter[i] += share * lost }
			for (word, fold) in folded(place) where fold.starts(with: plain) {
				addNext(&byLetter, place.vocabulary, word, typed, score(place, word))
			}
		}
		let total = byLetter.reduce(0, +)
		var shares: [UInt16: Float] = [:]
		for (i, share) in byLetter.enumerated() where share > 0 { shares[letters.all[i]] = Float(share / total) }
		return shares
	}

	/// The letters that follow a start, whatever stands before; kept for the short starts, which thousands of words share.
	private func lettersAfter(_ vocabulary: Vocabulary, _ typed: Units, _ plain: [UInt8]) -> [Double] {
		if let known = afterStart[vocabulary.language]?[typed] { return known }
		var byLetter = [Double](repeating: 0, count: letters.all.count)
		for i in vocabulary.folds(startingWith: plain) {
			addNext(&byLetter, vocabulary, vocabulary.placeAtFold(i), typed, vocabulary.aloneAtFold(i))
		}
		if typed.count <= WordEngine.keptStart { afterStart[vocabulary.language, default: [:]][typed] = byLetter }
		return byLetter
	}

	private func addNext(_ byLetter: inout [Double], _ vocabulary: Vocabulary, _ word: Int, _ typed: Units, _ score: Int) {
		guard let next = vocabulary.letter(of: word, at: typed.count), keepsAccents(typed, vocabulary, word),
			let letter = letters.all.firstIndex(of: next)
		else { return }
		byLetter[letter] += likelihood(of: score)
	}

	private func likelihood(of score: Int) -> Double { likelihood[max(0, min(WordEngine.certainScore, score))] }

	// ======= Correction =======

	/// Where the finger fell for a letter, in the unit of the keys.
	public struct Touch {
		public let x: Float
		public let y: Float

		public init(x: Float, y: Float) {
			self.x = x
			self.y = y
		}
	}

	/// What typing one letter for another costs, from where the finger fell when it is known.
	private func cost(_ typed: UInt16, _ meant: UInt16, _ touch: Touch?) -> Int {
		if letters.sameBase(typed, meant) { return costs.neighbour }
		if let touch, let toMeant = neighbours.square(from: meant, touch.x, touch.y),
			let toTyped = neighbours.square(from: typed, touch.x, touch.y)
		{
			let farther = ((toMeant - toTyped) * Float(costs.touchSquare) + 0.5).rounded(.down)
			return max(0, min(costs.other, Int(farther)))
		}
		return neighbours.touching(typed, meant) ? costs.neighbour : costs.other
	}

	/// Every spelling one mistake away, with what the mistake costs.
	private func collectEdits(_ word: Units, _ alphabet: Units, _ touches: [Touch]?, _ found: (Units, Int) -> Void) {
		for (i, c) in word.enumerated() {
			let before = i > 0 ? word[i - 1] : nil
			let after = i + 1 < word.count ? word[i + 1] : nil
			let slipped = [before, after].contains { $0.map { neighbours.touching(c, $0) } ?? false }
			var edited = word
			edited.remove(at: i)
			found(edited, c == before || c == after ? costs.doubled : slipped ? costs.neighbour : costs.other)
			edited = word
			if let after, c != after {
				edited.swapAt(i, i + 1)
				found(edited, costs.swapped)
				edited.swapAt(i, i + 1)
			}
			for letter in alphabet where letter != c {
				edited[i] = letter
				found(edited, cost(c, letter, touches?[i]))
			}
		}
		for i in 0...word.count {
			let before = i > 0 ? word[i - 1] : nil
			let after = i < word.count ? word[i] : nil
			var edited = word
			edited.insert(0, at: i)
			for letter in alphabet {
				edited[i] = letter
				found(edited, letter == before || letter == after ? costs.doubled : costs.missing)
			}
		}
	}

	/// Whether a word is right as it is typed: « Etat » may be a name, « etat » is « état ».
	private func isRight(_ word: Units, _ shape: Shape) -> Bool {
		if !knows(word) { return false }
		if shape != .lower || user.knows(word) || names.contains(word) { return true }
		if guards.contains(where: { $0.knows(word) && !$0.isOnlyName(word) }) { return true }
		return !guards.contains { $0.accented(VocabularyImage.utf8(word)) != nil }
	}

	/// Whether a lower-case word exists for this user.
	public func knows(_ word: Units) -> Bool {
		if user.knows(word) || names.contains(word) { return true }
		let apart = word.flatMap { WordEngine.apart[$0] ?? [$0] }
		return guards.contains { $0.knows(word) || $0.knows(apart) }
	}

	/// What the comparisons below put their answers in.
	private protocol Answers {
		/// The letters whose accents alone are no answer, or nil.
		var refused: [UInt8]? { get }
		mutating func add(_ candidate: Units, _ shown: Units, _ kind: Kind?, _ score: Int)
	}

	/// Every answer, not the winner alone.
	private struct Listing: Answers {
		var offers = Offers()
		var refused: [UInt8]? { nil }

		mutating func add(_ candidate: Units, _ shown: Units, _ kind: Kind?, _ score: Int) {
			if kind != nil { offers.add(candidate, shown, score) }
		}
	}

	/// The best and second-best answers, to refuse a guess between two.
	private struct Contest: Answers {
		/// Whether its answers are far from the letters, which asks for more proof.
		var isFar = false
		var refused: [UInt8]?
		private(set) var best: (word: Units, shown: Units, kind: Kind?, score: Int)?
		private var second: Int?

		mutating func add(_ candidate: Units, _ shown: Units, _ kind: Kind?, _ score: Int) {
			guard let best else {
				best = (candidate, shown, kind, score)
				return
			}
			if candidate == best.word {
				// Two languages may write it otherwise (« Cloud », « cloud »): the likelier one says how.
				if score > best.score { self.best = (candidate, shown, kind, score) }
			} else if score > best.score || (score == best.score && candidate.lexicographicallyPrecedes(best.word)) {
				second = best.score
				self.best = (candidate, shown, kind, score)
			} else {
				second = max(second ?? score, score)
			}
		}

		/// Whether another answer is about as likely.
		func isClose(_ margin: Int) -> Bool {
			guard let best, let second else { return false }
			return best.score - second < margin
		}
	}

	/// What a word already written could have been, best first: its other accents, then the words a mistake away.
	/// Unlike a correction, it answers for a right word too: the user asked.
	public func alternatives(_ context: Context, count: Int) -> [String] {
		precondition(count >= 1, "alternatives wanted: \(count)")
		let shape = letters.shape(context.typed)
		guard let typed = letters.toLower(context.typed), !typed.isEmpty, shape != .mixed else { return [] }
		let plain = letters.fold(typed)
		var accents = Listing()
		var mistakes = Listing()
		for place in places(context, user.after(context.second)) {
			compareSameLetters(place, typed, &accents)
			compareAccents(place, typed, plain, &accents)
			if typed.count < minWordLength { continue }
			compareEdits(place, typed, shape != .lower, nil, &mistakes)
			if !isRight(typed, shape) { compareSplits(place, context, typed, isGlued: true, &mistakes) }
		}
		var chosen: [Units] = []
		let answers = accents.offers.ranked() + mistakes.offers.ranked().prefix { $0.score >= minScore }
		for (shown, _) in answers where chosen.count < count {
			let text = letters.write(shown, shape)
			if text != context.typed, !chosen.contains(text) { chosen.append(text) }
		}
		return chosen.map(WordEngine.text)
	}

	/// What a finished word should have been, or nil to leave it alone.
	/// - Parameters:
	///   - next: The word after it, in lower case, which tells more: « ca va » is « ça va », « qe tu » is « que tu »;
	///     nil while there is none.
	///   - touches: Where the finger fell for each typed letter; nil when it is not known.
	public func correct(_ context: Context, next: Units? = nil, _ strength: Strength, touches: [Touch]? = nil) -> Correction? {
		let shape = letters.shape(context.typed)
		guard let typed = letters.toLower(context.typed), !typed.isEmpty else { return nil }
		precondition(touches.map { $0.count == typed.count } ?? true, "one touch for each letter")
		// « A » alone starts a sentence more often than it is an initial.
		if typed.count == 1, next == nil { return nil }
		// A capital inside a sentence is a name, but in a language that writes every noun with one.
		let isInside = shape == .title && !context.startsSentence
		if shape == .mixed || (isInside && capitalNouns == nil) { return nil }
		let places = places(context, user.after(context.second), next: next)

		let isKnown = knows(typed)
		if typed.contains(Letters.apostrophe) {
			return isKnown || isInside || shape == .upper ? nil : joined(places, typed, shape, strength)
		}
		let isBrief = typed.count < minLengthAccent
		func made(_ word: Units, _ kind: Kind) -> Correction {
			Correction(text: WordEngine.text(letters.write(word, shape)), kind: kind)
		}
		var accented: Units?
		if !isBrief || isKnown {
			let margin = (isBrief ? accentBriefMargin : accentMargin)[strength]!
			accented = withAccents(places, typed, margin, onlySeldom: isBrief && next == nil)
				.flatMap { isCapital($0, isInside) ? $0 : nil }
		}
		let isLeft = typed.count < minWordLength || (isKnown && isRight(typed, shape))
			|| (isInside && (typed.count < capitalNouns! || isPossessive(typed)))
			// Short capitals are initials more often than a mistake.
			|| shape == .upper
		if let accented, isKnown || isLeft { return made(accented, .accent) }
		if user.isKept(typed) { return nil }
		if isLeft {
			let isDoubtful = isKnown && next != nil && shape == .lower && !names.contains(typed) && !user.knows(typed)
			return isDoubtful ? outOfPlace(places, typed, touches, strength) : nil
		}

		if isSound(typed) { return nil }
		var contest = repeated(places, typed, shape, touches)
		if contest.best?.kind == nil {
			contest = mistaken(places, context, typed, shape, touches, isAlone: isBrief && next == nil)
			let once = isInside || isBrief ? nil : withoutRepeat(typed)
			let isFar = contest.isFar && contest.best?.kind == .edit
			let least = isFar ? next == nil ? minScoreFar : minScoreFarBefore : minScore
			let isFound = contest.best.map { $0.kind != nil && $0.score >= least } ?? false
			let margins = isBrief ? next == nil ? marginBriefAlone : marginBrief : isFar && next == nil ? marginFar : margin
			let isHalf = isFound && typed.count > minLengthAccent + 1 && contest.best?.word == once
			// The accents alone, or two words that an apostrophe joins, are no guess between two.
			let isSure = !isBrief && ((contest.best?.kind == .accent && accented != nil)
				|| (contest.best?.kind == .split && contest.best!.word.contains(Letters.apostrophe)))
			if !isFound || (contest.isClose(margins[strength]! / (isHalf ? 2 : 1)) && !isSure) {
				if let accented, !isBrief { return made(accented, .accent) }
				return isFound ? nil : once.map { made($0, .edit) }
			}
		}
		guard let best = contest.best, let kind = best.kind, isCapital(best.shown, isInside) else { return nil }
		return made(best.shown, kind)
	}

	/// A word that exists, but that both its neighbors deny: « je pense que sa va » is « ça va ».
	private func outOfPlace(_ places: [Place], _ typed: Units, _ touches: [Touch]?, _ strength: Strength) -> Correction? {
		let bare = letters.fold(typed).map(UInt16.init)
		func compare(_ place: Place, _ words: Set<Units>, _ contest: inout Contest) {
			// An accent is never typed by mistake: « là » is not « la ».
			for other in words where other != bare {
				let word = place.vocabulary.place(of: other)!
				contest.add(other, place.vocabulary.shown(word), .edit, score(place, word))
			}
		}
		var contest = Contest()
		var mixed = Contest()
		var endings = Contest()
		for place in places {
			compareEdits(place, typed, false, touches, &contest)
			compare(place, homophones.mixed(place.vocabulary, typed), &mixed)
			compare(place, homophones.endings(place.vocabulary, typed), &endings)
		}
		let itself = places.compactMap { place in place.vocabulary.place(of: typed).map { score(place, $0) } }
		guard let own = itself.max() else { return nil }
		let least = max(own, contest.best.map { $0.score - homophoneAhead } ?? own)
		for (heard, margin) in [(mixed, marginMixed), (endings, marginHomophone)] {
			if let best = heard.best, best.score - own >= margin[strength]!, best.score >= least {
				return Correction(text: WordEngine.text(best.shown), kind: .edit)
			}
		}
		guard let best = contest.best, best.score - own >= marginReal[strength]!, !contest.isClose(margin[strength]!) else {
			return nil
		}
		return Correction(text: WordEngine.text(best.shown), kind: .edit)
	}

	/// What a word that does not exist could be: a mistake away, then two words, then two mistakes away.
	/// - Parameter isAlone: Whether it is short and no next word tells more yet.
	private func mistaken(
		_ places: [Place], _ context: Context, _ typed: Units, _ shape: Shape, _ touches: [Touch]?, isAlone: Bool
	) -> Contest {
		let isBrief = typed.count < minLengthAccent
		var contest = Contest()
		if isAlone { contest.refused = letters.fold(typed) }
		for place in places {
			if !isAlone { compareSameLetters(place, typed, &contest) }
			compareEdits(place, typed, shape != .lower, touches, &contest)
			compareSplits(place, context, typed, isGlued: false, &contest)
			if !isBrief || isAlone { compareUnfinished(place, typed, &contest) }
		}
		if isBrief || contest.best.map({ $0.score >= minScore }) ?? false { return contest }
		contest = Contest()
		contest.isFar = true
		for place in places {
			compareSplits(place, context, typed, isGlued: true, &contest)
			compareUnfinished(place, typed, &contest)
			// A capital may be that of a name nobody listed: one mistake explains it, two do not.
			compareDistant(place, typed, shape == .lower && typed.count >= minLengthTwo ? 2 : 1, &contest)
		}
		return contest
	}

	/// A word whose apostrophe joins no two words: « aujourd’hiu ».
	private func joined(_ places: [Place], _ typed: Units, _ shape: Shape, _ strength: Strength) -> Correction? {
		var contest = Contest()
		for place in places { compareDistant(place, typed, 2, &contest) }
		guard let best = contest.best, let kind = best.kind, best.score >= minScore, !contest.isClose(marginFar[strength]!),
			best.word.dropFirst().contains(Letters.apostrophe), best.word.first != Letters.apostrophe
		else { return nil }
		return Correction(text: WordEngine.text(letters.write(best.shown, shape)), kind: kind)
	}

	private func compareDistant(_ place: Place, _ typed: Units, _ mistakes: Int, _ contest: inout Contest) {
		let vocabulary = place.vocabulary
		let known = signatures[vocabulary.language]
			?? (0..<vocabulary.foldCount).map { Distant.signature(vocabulary.fold(at: $0)) }
		signatures[vocabulary.language] = known
		let distant = Distant(near: neighbours, costs: .init(
			neighbour: costs.neighbour, doubled: costs.doubled, swapped: costs.swapped, missing: costs.missing, added: costs.added))
		for (word, cost) in distant.find(vocabulary, known, letters.fold(typed), mistakes: mistakes) {
			let text = vocabulary.word(word)
			if vocabulary.isOnlyName(text) { continue }
			let both = cost + (place.next == nil ? costs.second : costs.secondBefore)
			contest.add(text, vocabulary.shown(word), .edit, score(place, word) - both)
		}
	}

	/// The places where a letter is repeated at least so many times.
	private static func runs(_ typed: Units, atLeast least: Int) -> [Range<Int>] {
		var found: [Range<Int>] = []
		var start = 0
		while start < typed.count {
			let end = typed[start...].firstIndex { $0 != typed[start] } ?? typed.count
			if end - start >= least { found.append(start..<end) }
			start = end
		}
		return found
	}

	/// No word has three times the same letter: the likeliest one with two or one of them.
	private func repeated(_ places: [Place], _ typed: Units, _ shape: Shape, _ touches: [Touch]?) -> Contest {
		var contest = Contest()
		for run in WordEngine.runs(typed, atLeast: 3) {
			for place in places { compareEdits(place, typed, shape != .lower, touches, &contest) }
			for kept in 1...2 {
				let shorter = Units(typed[..<(run.lowerBound + kept)] + typed[run.upperBound...])
				for place in places {
					let vocabulary = place.vocabulary
					if let word = vocabulary.place(of: shorter) {
						let left = (run.count - kept) * costs.doubled
						contest.add(shorter, vocabulary.shown(word), .edit, score(place, word) - left)
					} else if vocabulary.knows(shorter) {
						contest.add(shorter, shorter, .edit, 0)
					} else {
						compareAccents(place, shorter, letters.fold(shorter), &contest)
					}
				}
			}
		}
		return contest
	}

	/// « Brrr », « pfff »: a sound held, without a vowel.
	private func isSound(_ typed: Units) -> Bool {
		!typed.contains { WordEngine.vowels.contains(letters.fold([$0])[0]) } && !WordEngine.runs(typed, atLeast: 3).isEmpty
	}

	/// The only known word with a doubled letter written once. It may be a word that is never offered: the user is
	/// writing it.
	private func withoutRepeat(_ typed: Units) -> Units? {
		var found: Units?
		for run in WordEngine.runs(typed, atLeast: 2) {
			let shorter = Units(typed[...run.lowerBound] + typed[run.upperBound...])
			let isKnown = languages.contains { vocabulary in
				vocabulary.place(of: shorter).map { vocabulary.alone($0) >= usual }
					?? (shorter.count >= minLengthTwo && vocabulary.knows(shorter))
			}
			if !isKnown { continue }
			if found != nil { return nil }
			found = shorter
		}
		return found
	}

	/// Whether a word is a known one with the « s » of « Berlins ».
	private func isPossessive(_ lower: Units) -> Bool {
		lower.last == WordEngine.possessive && isRight(lower.dropLast(), .title)
	}

	/// Whether an answer has a capital of its own, which one inside a sentence needs: a name is no noun mistyped.
	private func isCapital(_ shown: Units, _ isNeeded: Bool) -> Bool { !isNeeded || letters.shape(shown) == .title }

	/// The word typed without its accents, as it is shown, or nil. What the user took back is left as typed,
	/// and so is a word that is right without them: in its own language unless the accented one is much
	/// likelier here, in another one unless it is as likely.
	/// - Parameter onlySeldom: Whether the bare word has to be a much rarer one: it is short, and nothing follows it yet.
	private func withAccents(_ places: [Place], _ typed: Units, _ margin: Int, onlySeldom: Bool = false) -> Units? {
		if names.contains(typed) || user.isKept(typed) { return nil }
		let plain = letters.fold(typed)
		var contest = Contest()
		for place in places { compareAccents(place, typed, plain, &contest) }
		guard let best = contest.best else { return nil }
		func alone(_ vocabulary: Vocabulary, _ word: Units) -> Int { vocabulary.place(of: word).map(vocabulary.alone) ?? 0 }
		let common = languages.map { alone($0, best.word) }.max()!
		for vocabulary in guards where vocabulary.knows(typed) {
			guard let place = places.first(where: { $0.vocabulary === vocabulary }) else {
				if common < alone(vocabulary, typed) - foreignAccent { return nil }
				continue
			}
			// A rare word with no known frequency (« anticipe ») cannot be weighed: it is left alone, but beside a usual one
			// of another language (« derriere » is an English word too).
			guard let itself = vocabulary.place(of: typed) else {
				if common >= usual, !vocabulary.knows(best.word) { continue }
				return nil
			}
			// « voila » is written now and then; « voilà » is what is meant nearly every time.
			let least = onlySeldom ? seldomBrief[vocabulary.language] : seldomBare
			let isSeldom = typed == plain.map(UInt16.init) && least.map { common - vocabulary.alone(itself) >= $0 } ?? false
			if onlySeldom, !isSeldom { return nil }
			let asked = !vocabulary.knows(best.word) ? 0 : isSeldom ? margin / 2 : margin
			if best.score - score(place, itself) < asked { return nil }
		}
		return best.shown
	}

	/// The words that differ from the typed one by the accents left out.
	private func compareAccents(_ place: Place, _ typed: Units, _ plain: [UInt8], _ contest: inout some Answers) {
		let vocabulary = place.vocabulary
		for i in vocabulary.folds(equalTo: plain) {
			let word = vocabulary.placeAtFold(i)
			let accented = vocabulary.word(word)
			guard accented.count == typed.count, accented != typed, keepsAccents(typed, accented) else { continue }
			contest.add(accented, vocabulary.shown(word), .accent, score(place, word))
		}
		guard let listed = vocabulary.accented(plain), listed != typed, vocabulary.place(of: listed) == nil,
			keepsAccents(typed, listed)
		else { return }
		contest.add(listed, listed, .accent, 0)
	}

	/// Whether a spelling is a word without its accents, and no word by itself in a language the user writes.
	public func lacksAccents(_ lower: Units) -> Bool {
		withAccents(places(Context([], Context.break, []), [:]), lower, WordEngine.certainScore) != nil
	}

	/// The words that differ by accents or an apostrophe alone.
	private func compareSameLetters(_ place: Place, _ typed: Units, _ contest: inout some Answers) {
		let vocabulary = place.vocabulary
		for i in vocabulary.folds(equalTo: letters.fold(typed)) {
			let word = vocabulary.placeAtFold(i)
			contest.add(vocabulary.word(word), vocabulary.shown(word), .accent, score(place, word))
		}
	}

	/// The user may have stopped before the end of a longer word: that answer competes, and changes nothing.
	private func compareUnfinished(_ place: Place, _ typed: Units, _ contest: inout Contest) {
		let vocabulary = place.vocabulary
		let start = letters.fold(typed)
		let longer = vocabulary.folds(startingWith: start).dropFirst(vocabulary.folds(equalTo: start).count)
		guard var best = longer.first else { return }
		for i in longer where vocabulary.aloneAtFold(i) > vocabulary.aloneAtFold(best) { best = i }
		contest.add(typed, typed, nil, score(place, vocabulary.placeAtFold(best)) - costs.unfinished)
	}

	private func compareEdits(
		_ place: Place, _ typed: Units, _ capital: Bool, _ touches: [Touch]?, _ contest: inout some Answers
	) {
		let vocabulary = place.vocabulary
		var found: [Int: Int] = [:]
		collectEdits(typed, vocabulary.alphabet, touches) { word, cost in
			guard let known = vocabulary.place(of: word) else { return }
			found[known] = min(found[known] ?? cost, cost)
		}
		for (known, cost) in found {
			let word = vocabulary.word(known)
			// A name is written with its capital: a word without one is no mistake for it.
			if !capital, vocabulary.isOnlyName(word) { continue }
			if let refused = contest.refused, letters.fold(word) == refused { continue }
			contest.add(word, vocabulary.shown(known), .edit, score(place, known) - cost)
		}
	}

	/// Two words typed without their space, or with a key beside the space bar.
	/// - Parameter isGlued: Whether nothing else explains the letters, which makes two words of them likelier.
	private func compareSplits(
		_ place: Place, _ context: Context, _ typed: Units, isGlued: Bool, _ contest: inout some Answers
	) {
		let parting = isGlued ? glued[place.vocabulary.language]! : self.parting
		for cut in 1..<max(1, typed.count) {
			let head = Units(typed[..<cut])
			let tail = Units(typed[cut...])
			split(place, context, head + [Letters.apostrophe], tail, nil, &contest)
			// « qu » never stands alone: « quil » is « qu’il ».
			if cut < minPartLength || place.vocabulary.place(of: head + [Letters.apostrophe]) != nil { continue }
			if tail.count >= minPartLength { split(place, context, head, tail, parting, &contest) }
			if tail.count - 1 >= minPartLength, neighbours.besideSpace(tail[0]) {
				split(place, context, head, Units(tail.dropFirst()), parting, &contest)
			}
		}
	}

	/// - Parameter parting: What the missing space needs; nil when an apostrophe joins the two words.
	private func split(
		_ place: Place, _ context: Context, _ head: Units, _ tail: Units, _ parting: Parting?, _ contest: inout some Answers
	) {
		let vocabulary = place.vocabulary
		guard let first = vocabulary.place(of: head), let second = vocabulary.place(of: tail) else { return }
		if let parting, min(vocabulary.alone(first), vocabulary.alone(second)) < parting.least { return }
		let after = score(self.place(vocabulary, Context(context.second, head, []), user.after(head)), second)
		// Both scores are per billion: together they count that twice.
		let total = score(place, first) + after - WordEngine.certainScore - (parting?.cost ?? costs.apostrophe)
		let between = parting == nil ? [] : WordEngine.space
		contest.add(head + between + tail, vocabulary.shown(first) + between + vocabulary.shown(second), .split, total)
	}
}
