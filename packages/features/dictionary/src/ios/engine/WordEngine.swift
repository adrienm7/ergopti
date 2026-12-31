// packages/features/dictionary/src/ios/engine/WordEngine.swift

import Foundation

/// Predicts, completes and corrects words from the ones before them. One
/// ranking serves the three: the score of a word in its context, minus what the
/// mistakes between it and the typed letters cost. Replays the recorded cases
/// of the Java engine. Not to be asked from two threads at once.
public final class WordEngine {
	/// Why a word was corrected.
	public enum Kind: String {
		case accent, edit, split, join, grammar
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
		/// Whether a rule leaves no other word: « il faut que tu fasses ».
		var isSure = false
		/// Whether a verb after its pronoun tells more than a slip that wrote another word: « il ai » is « il a », not « ait ».
		var isFirm = false
	}

	private struct Costs {
		let neighbour, brushed, doubled, swapped, spaceHit, missing, other, unfinished, apostrophe, touchSquare: Int
		/// What a touch that wrote no letter gives to the word that has the one beside it.
		let strayGain: Int
		/// A sound written another way, and a name nobody listed typed for one that is.
		let sound, name: Int
		/// What two mistakes cost besides each of them, before the next word is known and after.
		let added, second, secondBefore: Int

		init(_ rules: Rules) throws {
			func cost(_ name: String) throws -> Int { try rules.number("correction.cost_\(name)") }
			neighbour = try cost("neighbour")
			brushed = try cost("brushed")
			doubled = try cost("doubled")
			swapped = try cost("swapped")
			spaceHit = try cost("space_hit")
			missing = try cost("missing")
			other = try cost("other")
			unfinished = try cost("unfinished")
			apostrophe = try cost("apostrophe")
			touchSquare = try cost("touch_square")
			strayGain = try rules.number("correction.gain_stray")
			sound = try cost("sound")
			name = try cost("name")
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

	/// How much each witness around a word counts, in percent: the words before, the next one, and their kinds.
	private struct Shares {
		let before, next, grammar: Int
		/// The second word after, seen behind the word and the next one.
		let beyond: Int

		init(_ rules: Rules, _ group: String) throws {
			before = try rules.number("shares.\(group).before")
			next = try rules.number("shares.\(group).next")
			grammar = try rules.number("shares.\(group).grammar")
			beyond = try rules.number("shares.\(group).beyond")
		}
	}

	/// How much likelier than another an answer must be: what its language says, else what all of them do.
	private struct Margin {
		private let common: [Strength: Int]
		private var own: [String: [Strength: Int]] = [:]

		init(_ rules: Rules, _ name: String, _ languages: [Vocabulary] = []) throws {
			common = try rules.strengths("correction.\(name)")
			for vocabulary in languages {
				own[vocabulary.language] = try rules.strengthsIfAny("languages.\(vocabulary.language).\(name)")
			}
		}

		subscript(_ strength: Strength) -> Int { common[strength]! }
		subscript(_ vocabulary: Vocabulary, _ strength: Strength) -> Int { (own[vocabulary.language] ?? common)[strength]! }
	}

	private static let certainScore = 90
	/// The score after a context of a word never seen there.
	private static let unseen = -1
	private static let percent: Float = 100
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
	private let conjugations: Conjugations
	/// What the gender of a noun asks of the word before it: « die schönen Frau ».
	private let genders: Genders
	/// For each language, the words that written alone are always another one: « u » is « you ».
	private let shorthands: [String: [Units: Units]]
	/// Whether the words are made to agree with each other: the verb with its subject, and the endings that the word
	/// before allows alone (« vous avez mangé », « des voitures »). On unless the user turns it off.
	public var grammar = true
	/// For each language, how another country writes some letters inside a word, and how the dictionary does.
	private let spellings: [String: [[Units]]]
	/// For each language, two ways to write one sound, without accents: « o », « au ».
	private let sounds: [String: [[[UInt8]]]]
	/// For a word to correct, between two forms of one word, and for the ends offered.
	private let sentence, form, ending: Shares
	/// The most the second word after says.
	private let maxBeyond: Int
	/// The words that are neither offered nor written by a correction, in lower case: typed as they are, they stay.
	private var coarse: Set<Units> = []
	/// How every language words are offered in uses an apostrophe and a dot.
	private let signs: Context.Signs
	/// How many of the most frequent ends of a word are compared in their context.
	private let compared: Int

	private let costs: Costs
	private let parting: Parting
	/// The same, by language, when nothing else explains the letters.
	private let glued: [String: Parting]
	private let step, detected, maxForeign, unknown, minLengthMistake: Int
	private let gain, newWordScore, pairScore: Int
	private let minPartLength, minWordLength, minLengthAccent, minLengthJoined: Int
	/// From how many letters two mistakes are looked for.
	private let minLengthTwo: Int
	private let foreignAccent, seldomBare, usual, homophoneAhead: Int
	private let minScore, minScoreFar, minScoreFarBefore: Int
	/// The same as seldomBare for a short word that no next one explains yet, in the languages that have it.
	private let seldomBrief: [String: Int]
	/// From how many letters a word with a capital inside a sentence is corrected; nil when only names have one.
	private let capitalNouns: Int?
	private let offeredScore: [Strength: Int]
	private let accentMargin, accentAloneMargin, accentBriefMargin, accentBriefAloneMargin: Margin
	private let margin, marginFar, marginBrief, marginBriefAlone, marginShortAlone, marginJoined: Margin
	private let marginReal, marginMixed, marginElided, marginBound, marginAgreed, marginHomophone, marginChosen: Margin
	private let marginTold, marginGrouped, marginKept, marginOpened, marginNoun, marginCalled, marginGender: Margin
	private let marginForm, marginBeyond, marginSign, marginConjugated: Margin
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
		let subjects = try Subjects(rules, languages, letters)
		homophones = try Homophones(rules, languages, subjects)
		conjugations = try Conjugations(rules, languages, letters, subjects, homophones)
		genders = try Genders(rules, languages)
		shorthands = try languages.reduce(into: [:]) { found, vocabulary in
			let pairs = try rules.sets("languages.\(vocabulary.language).shorthands")
			found[vocabulary.language] = Dictionary(uniqueKeysWithValues: pairs.map { ($0[0], $0[1]) })
		}
		func sets(_ name: String) throws -> [String: [[Units]]] {
			try guards.reduce(into: [:]) { $0[$1.language] = try rules.sets("languages.\($1.language).\(name)") }
		}
		spellings = try sets("spellings")
		sounds = try sets("sounds").mapValues { $0.map { $0.map(VocabularyImage.utf8) } }
		sentence = try Shares(rules, "sentence")
		form = try Shares(rules, "form")
		ending = try Shares(rules, "ending")
		compared = try rules.number("suggestion.compared")
		maxBeyond = try rules.number("shares.max_beyond")
		signs = try rules.signs(languages.map(\.language))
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
		minLengthJoined = try rules.number("correction.min_length_joined")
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
		margin = try Margin(rules, "margin")
		marginFar = try Margin(rules, "margin_far")
		marginBrief = try Margin(rules, "margin_brief")
		marginBriefAlone = try Margin(rules, "margin_brief_alone")
		marginShortAlone = try Margin(rules, "margin_short_alone")
		marginJoined = try Margin(rules, "margin_joined", languages)
		marginBound = try Margin(rules, "margin_bound", languages)
		marginAgreed = try Margin(rules, "margin_agreed", languages)
		marginTold = try Margin(rules, "margin_told", languages)
		marginGrouped = try Margin(rules, "margin_grouped", languages)
		marginKept = try Margin(rules, "margin_kept", languages)
		marginOpened = try Margin(rules, "margin_opened", languages)
		marginNoun = try Margin(rules, "margin_noun", languages)
		marginCalled = try Margin(rules, "margin_called", languages)
		marginGender = try Margin(rules, "margin_gender", languages)
		marginForm = try Margin(rules, "margin_form", languages)
		marginBeyond = try Margin(rules, "margin_beyond", languages)
		marginSign = try Margin(rules, "margin_sign")
		marginConjugated = try Margin(rules, "margin_conjugated", languages)
		marginReal = try Margin(rules, "margin_real", languages)
		marginMixed = try Margin(rules, "margin_mixed", languages)
		marginElided = try Margin(rules, "margin_elided", languages)
		marginHomophone = try Margin(rules, "margin_homophone", languages)
		marginChosen = try Margin(rules, "margin_chosen", languages)
		accentMargin = try Margin(rules, "accent_margin", languages)
		accentAloneMargin = try Margin(rules, "accent_alone_margin", languages)
		accentBriefMargin = try Margin(rules, "accent_before_margin", languages)
		accentBriefAloneMargin = try Margin(rules, "accent_brief_alone_margin", languages)
	}

	private static func text(_ word: Units) -> String { String(decoding: word, as: UTF16.self) }

	/// The words that are never offered nor the result of a correction: those of never_suggested.txt, unless the user wants
	/// them like any other (then nothing). Typed as they are, they stay: they are words. One that another language of the
	/// user has too, and uses more, is an everyday word there: « con » is « with » in Spanish.
	/// - Parameter words: In lower case, by language.
	public func setCoarse(_ words: [String: Set<Units>]) {
		coarse = Set(words.flatMap { language, list in list.filter { !isUsualElsewhere($0, language, words) } })
	}

	private func isUsualElsewhere(_ word: Units, _ language: String, _ coarser: [String: Set<Units>]) -> Bool {
		func use(_ vocabulary: Vocabulary) -> Int? { vocabulary.place(of: word).map(vocabulary.alone) }
		let others = languages.filter { $0.language != language && coarser[$0.language]?.contains(word) != true }
		guard let elsewhere = others.compactMap(use).max() else { return false }
		return languages.first { $0.language == language }.flatMap(use).map { elsewhere > $0 } ?? true
	}

	/// Whether the last words are certainly not in this language: they say as much against it as they ever can.
	public func isForeign(_ language: String, _ context: Context) -> Bool {
		languages.first { $0.language == language }.map { behind($0, context) >= maxForeign } ?? false
	}

	/// The language the last words are in, or nil when they do not tell one from the others.
	public func language(of context: Context) -> String? {
		let likeliest = languages.filter { behind($0, context) == 0 }
		return context.earlier.isEmpty || likeliest.count != 1 ? nil : likeliest[0].language
	}

	/// The languages that have a lower-case word.
	public func languages(of word: Units) -> [String] { languages.filter { $0.knows(word) }.map(\.language) }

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
		var next: (word: Int, anywhere: Int)?
		/// The word after the next one, when both are known, and its score after the next one alone.
		var beyond: (word: Int, usual: Int)?
		/// The word before, which tells the next one too: « tout à fait ».
		var previous: Units = []
		/// How much what stands around counts, and the class of each word there, nil while it is not known.
		/// Neither when the kinds of words are not asked.
		var weighing: (shares: Shares, around: [Int?])?
		/// Whether what the user types often is likelier here. Often typed is not right: « j’ai manger », « bon jour ».
		var countsUse = true

		/// How much likelier the next word is after this one than anywhere.
		func leadsOn(_ word: Units) -> Int {
			guard let next, let after = vocabulary.after(word) else { return 0 }
			var best = after.score(of: next.word) ?? WordEngine.unseen
			if let both = vocabulary.after(previous, word) { best = max(best, both.score(of: next.word) ?? WordEngine.unseen) }
			return max(0, best - next.anywhere)
		}

		/// How much likelier the second word after is behind this one than behind the next one alone.
		func reachesOn(_ word: Units, most: Int) -> Int {
			guard let next, let beyond, let both = vocabulary.after(word, vocabulary.word(next.word)) else { return 0 }
			return max(0, min(most, (both.score(of: beyond.word) ?? WordEngine.unseen) - beyond.usual))
		}

		/// What the words around say of a word by their kinds.
		func agreement(_ around: [Int?], _ word: Int) -> Int {
			var total = 0
			for (i, kind) in around.enumerated() { if let kind { total += vocabulary.agreement(i, kind, word) } }
			return total
		}

		/// Whether what stands after the word is known.
		var isFollowed: Bool { weighing?.around.last! != nil }

		/// The words the context names, best first, those of the two words before last.
		var named: [Int] { (pair?.words ?? []) + (triple?.words ?? []) }
	}

	/// The place of a context, where only the words seen after others count.
	private func place(_ vocabulary: Vocabulary, _ context: Context, _ learnedAfter: [Units: Int]) -> Place {
		let triple = vocabulary.after(context.first, context.second)
		return Place(
			vocabulary: vocabulary, pair: vocabulary.after(context.second), triple: triple, learnedAfter: learnedAfter,
			lost: triple == nil ? 0 : step, foreign: languages.count < 2 ? 0 : behind(vocabulary, context)
		)
	}

	/// The place of a context in every language words are offered in.
	private func places(_ context: Context, _ learnedAfter: [Units: Int]) -> [Place] {
		languages.map { place($0, context, learnedAfter) }
	}

	/// The place of a word to correct, where the kinds of the words around speak too.
	/// - Parameters:
	///   - next: The word after it, nil while it is not known.
	///   - beyond: The word after the next one.
	///   - countsUse: Whether what the user types often is likelier.
	private func judged(
		_ vocabulary: Vocabulary, _ context: Context, _ learnedAfter: [Units: Int], next: Units?, beyond: Units? = nil,
		countsUse: Bool
	) -> Place {
		var place = weighed(place(vocabulary, context, learnedAfter), context, sentence, next: next)
		place.next = next.flatMap(vocabulary.place).map { ($0, vocabulary.alone($0) - step) }
		place.countsUse = countsUse
		if let next = place.next, let second = beyond.flatMap(vocabulary.place) {
			let after = vocabulary.after(vocabulary.word(next.word)).map { $0.score(of: second) ?? WordEngine.unseen } ?? 0
			place.beyond = (second, max(vocabulary.alone(second) - step, after) - step)
		}
		return place
	}

	private func weighed(_ place: Place, _ context: Context, _ shares: Shares, next: Units? = nil) -> Place {
		var weighed = place
		let before = [context.third, context.first, context.second].map(place.vocabulary.classOf)
		weighed.weighing = (shares, before + [next.map(place.vocabulary.classOf)])
		weighed.previous = context.second
		return weighed
	}

	/// The same place when another word follows.
	private func followed(_ place: Place, by following: Units) -> Place {
		guard let around = place.weighing?.around else { return place }
		var followed = place
		(followed.next, followed.beyond, followed.previous) = (nil, nil, [])
		followed.weighing = (sentence, around.dropLast() + [place.vocabulary.classOf(following)])
		return followed
	}

	/// The place that follows this one once a word stands there.
	private func after(_ place: Place, _ context: Context, _ word: Units) -> Place {
		let vocabulary = place.vocabulary
		var after = self.place(vocabulary, Context(context.second, word, []), user.after(word))
		(after.next, after.previous, after.countsUse) = (place.next, word, place.countsUse)
		if let around = place.weighing?.around {
			let isFirst = context.second == Context.start || context.second == Context.break
			after.weighing = (
				sentence, [isFirst ? vocabulary.classOf([]) : around[1], around[2], vocabulary.classOf(word), around[3]]
			)
		}
		return after
	}

	private func withoutContext(_ place: Place, _ alone: Int) -> Int { alone - step - place.lost - place.foreign }

	private func score(_ place: Place, _ word: Int) -> Int {
		guard let weighing = place.weighing else { return seen(place, word, place.vocabulary.word(word)) }
		return score(place, word, weighing.shares)
	}

	/// The score of a word against another form of it. That a rare form was never seen before the next word says little
	/// (« vous parlez allemand » beside « parler allemand »): what kind of word stands there says more.
	private func scoreAsForm(_ place: Place, _ word: Int) -> Int { score(place, word, form) }

	/// What each witness says of a word to correct, each for its share: the words around seen with it, and its kind.
	private func score(_ place: Place, _ word: Int, _ shares: Shares) -> Int {
		let text = place.vocabulary.word(word)
		let anywhere = withoutContext(place, place.vocabulary.alone(word))
		let before = max(0, seen(place, word, text) - anywhere) * shares.before
		// A word is judged where the kinds of the words around are known: `judged` and `weighed` read them.
		let kinds = place.agreement(place.weighing!.around, word)
		let after = place.leadsOn(text) * shares.next + place.reachesOn(text, most: maxBeyond) * shares.beyond
		let said = before + after + kinds * shares.grammar
		return anywhere + WordEngine.rounded(Float(said) / WordEngine.percent)
	}

	/// The score of a word from those seen after the words before.
	private func seen(_ place: Place, _ word: Int, _ text: Units) -> Int {
		var best = withoutContext(place, place.vocabulary.alone(word))
		if let named = place.triple?.score(of: word) { best = max(best, named - place.foreign) }
		if let named = place.pair?.score(of: word) { best = max(best, named - place.lost - place.foreign) }
		if !place.countsUse { return best }
		if let extra = user.extra(of: text) { best += gain + extra }
		return withPair(place.learnedAfter[text], best)
	}

	/// The nearest whole number, a half going up as in Java.
	private static func rounded(_ value: Float) -> Int { Int((Double(value) + 0.5).rounded(.down)) }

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
		var places = places(context, learnedAfter)
		// The start of a sentence says too little of the kind of its first word.
		if !typed.isEmpty, !context.startsSentence { places = places.map { weighed($0, context, ending) } }
		for place in places {
			if typed.isEmpty { offerNext(place, &offers) } else { offerEndings(place, typed, count, &offers) }
		}
		offerLearned(places, learnedAfter, typed, &offers)
		offers.remove(typed)
		if typed.isEmpty, context.takesCapital { shape = .title }
		let likely = offers.ranked().prefix { $0.score >= offeredScore[strength]! }
		return likely.lazy.filter { self.isOffered($0.shown, typed: context.typed) }.prefix(count).map {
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
		// One more than wanted, since the typed word itself is not offered; and more than that, since the most frequent
		// ones are not always the kind of word that stands here.
		let wanted = max(count + 1, compared)
		var best: [(word: Int, alone: Int)] = []
		func comesBefore(_ word: Int, _ alone: Int, _ other: (word: Int, alone: Int)) -> Bool {
			alone != other.alone ? alone > other.alone : vocabulary.isBefore(word, other.word)
		}
		for i in vocabulary.folds(startingWith: plain) {
			let alone = vocabulary.aloneAtFold(i)
			let word = vocabulary.placeAtFold(i)
			if best.count == wanted, !comesBefore(word, alone, best[wanted - 1]) { continue }
			if !keepsAccents(typed, vocabulary, word) { continue }
			best.insert((word, alone), at: best.firstIndex { comesBefore(word, alone, $0) } ?? best.count)
			if best.count > wanted { best.removeLast() }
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

	/// The same for a word of a vocabulary, read only when an accent was typed: nothing else can refuse it.
	private func keepsAccents(_ typed: Units, _ vocabulary: Vocabulary, _ word: Int) -> Bool {
		!typed.contains(where: letters.isAccented) || letters.keepsAccents(typed, vocabulary.word(word))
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
			return max(0, min(costs.other, WordEngine.rounded((toMeant - toTyped) * Float(costs.touchSquare))))
		}
		return neighbours.touching(typed, meant) ? costs.neighbour : costs.other
	}

	/// What a letter too many costs when the finger aimed at the one beside it: nobody brushes a key in its middle.
	private func brushed(_ typed: UInt16, _ aimed: UInt16, _ touch: Touch?) -> Int {
		if !neighbours.touching(typed, aimed) { return costs.other }
		return touch == nil ? costs.brushed : max(costs.neighbour, cost(typed, aimed, touch))
	}

	/// Every spelling one mistake away, with what the mistake costs.
	private func collectEdits(_ word: Units, _ alphabet: Units, _ touches: [Touch]?, _ found: (Units, Int) -> Void) {
		for (i, c) in word.enumerated() {
			let before = i > 0 ? word[i - 1] : nil
			let after = i + 1 < word.count ? word[i + 1] : nil
			let slipped = [before, after].map { $0.map { brushed(c, $0, touches?[i]) } ?? costs.other }.min()!
			var edited = word
			edited.remove(at: i)
			found(edited, c == before || c == after ? costs.doubled : slipped)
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
	public func knows(_ word: Units) -> Bool { user.knows(word) || names.contains(word) || isListed(word) }

	private static func alone(_ vocabulary: Vocabulary, _ word: Units) -> Int { vocabulary.place(of: word).map(vocabulary.alone) ?? 0 }

	/// How likely a lower-case word is without its sentence, in zipf10; 1 when no text shows it, 0 when it does not exist.
	public func likely(_ word: Units) -> Int {
		knows(word) ? languages.reduce(1) { max($0, WordEngine.alone($1, word)) } : 0
	}

	/// Whether the user alone writes a lower-case word, often enough to be one.
	private func isOwn(_ word: Units) -> Bool { user.knows(word) && !isListed(word) }

	/// Whether a language has a lower-case word, whatever the user typed: such a word may still be the wrong one.
	public func isListed(_ word: Units) -> Bool {
		let apart = word.flatMap { WordEngine.apart[$0] ?? [$0] }
		return guards.contains { $0.knows(word) || $0.knows(apart) || isOtherSpelling($0, word) }
	}

	/// Whether a word is a known one as another country writes it: « realised », « colour ».
	private func isOtherSpelling(_ vocabulary: Vocabulary, _ word: Units) -> Bool {
		spellings[vocabulary.language]!.contains { pair in
			let last = (minLengthAccent..<max(minLengthAccent, word.count)).last { word[$0...].starts(with: pair[0]) }
			return last.map { vocabulary.knows(Units(word[..<$0] + pair[1] + word[($0 + pair[0].count)...])) } ?? false
		}
	}

	/// What the comparisons below put their answers in.
	private protocol Answers {
		/// The letters whose accents alone are no answer, or nil.
		var refused: [UInt8]? { get }
		mutating func take(_ candidate: Units, _ shown: Units, _ kind: Kind?, _ score: Int)
	}

	/// Every answer, not the winner alone.
	private struct Listing: Answers {
		var offers = Offers()
		var refused: [UInt8]? { nil }

		mutating func take(_ candidate: Units, _ shown: Units, _ kind: Kind?, _ score: Int) {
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

		mutating func take(_ candidate: Units, _ shown: Units, _ kind: Kind?, _ score: Int) {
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

	/// Puts an answer in a comparison, but for « d’ », which leads to a word: it never stands before a space.
	private func add(
		_ candidate: Units, _ shown: Units, _ kind: Kind?, _ score: Int, to answers: inout some Answers
	) {
		if candidate.last != Letters.apostrophe { answers.take(candidate, shown, kind, score) }
	}

	/// What a word already written could have been, best first: its other accents, then its other forms (« voiture » and
	/// « voitures », « mange » and « mangent »), then the words a mistake away.
	/// Unlike a correction, it answers for a right word too: the user asked.
	public func alternatives(_ context: Context, count: Int) -> [String] {
		precondition(count >= 1, "alternatives wanted: \(count)")
		let shape = letters.shape(context.typed)
		guard let typed = letters.toLower(context.typed), !typed.isEmpty, shape != .mixed else { return [] }
		let plain = letters.fold(typed)
		var accents = Listing()
		var forms = Listing()
		var mistakes = Listing()
		for place in places(context, user.after(context.second)) {
			compareSameLetters(place, plain, &accents)
			compareAccents(place, typed, plain, &accents)
			if place.vocabulary.place(of: typed) != nil {
				let others = homophones.others(place.vocabulary, typed).union(conjugations.others(place.vocabulary, typed))
				compare(place, typed, others, areForms: false, &forms)
			}
			if typed.count < minWordLength { continue }
			compareEdits(place, typed, shape != .lower, nil, &mistakes)
			if !isRight(typed, shape) { compareSplits(place, context, typed, isGlued: true, &mistakes) }
		}
		var chosen: [Units] = []
		let answers = accents.offers.ranked() + forms.offers.ranked() + mistakes.offers.ranked().prefix { $0.score >= minScore }
		for (shown, _) in answers where chosen.count < count {
			let text = letters.write(shown, shape)
			if text != context.typed, !chosen.contains(text), isOffered(text, typed: context.typed) { chosen.append(text) }
		}
		return chosen.map(WordEngine.text)
	}

	/// What a finished word should have been, or nil to leave it alone.
	/// - Parameters:
	///   - next: The word after it, in lower case, which tells more: « ca va » is « ça va », « qe tu » is « que tu »;
	///     `Context.start` when the sentence ends there, `Context.break` before a comma, a quote or a number; nil while
	///     it is not known.
	///   - beyond: The word after the next one, or a mark: to ask once it stands there, for a word left as it was typed.
	///   - touches: Where the finger fell for each typed letter; nil when it is not known.
	///   - strays: The touches near the edge of their key, on the side of a letter, that the user did not mean.
	public func correct(
		_ context: Context, next: Units? = nil, beyond: Units? = nil, _ strength: Strength, touches: [Touch]? = nil,
		strays: [Stray] = []
	) -> Correction? {
		offered(judge(context, next: next, beyond: beyond, strength, touches: touches, strays: strays), typed: context.typed)
	}

	/// A correction, unless it writes a word that is never offered.
	private func offered(_ made: Correction?, typed: Units) -> Correction? {
		made.flatMap { isOffered(Units($0.text.utf16), typed: typed) ? $0 : nil }
	}

	/// Whether a word may be offered or written by a correction of what was typed.
	private func isOffered(_ shown: Units, typed: Units) -> Bool {
		guard !coarse.isEmpty, let lower = letters.toLower(shown), coarse.contains(lower) else { return true }
		return letters.toLower(typed).map { WordEngine.isRepeating($0, lower) } ?? false
	}

	/// Whether what was typed is this word with a letter held too long: nobody else's word, the user wrote it.
	private static func isRepeating(_ typed: Units, _ word: Units) -> Bool {
		if typed.count <= word.count { return false }
		var at = 0
		for letter in typed {
			if at < word.count, letter == word[at] { at += 1 } else if at == 0 || letter != word[at - 1] { return false }
		}
		return at == word.count
	}

	private func judge(
		_ context: Context, next: Units?, beyond: Units?, _ strength: Strength, touches: [Touch]?, strays: [Stray]
	) -> Correction? {
		precondition(beyond == nil || next != nil, "a second word after no next one")
		let alone = judgedAlone(context, next: next, beyond: beyond, strength, touches: touches, strays: strays)
		guard let typed = letters.toLower(context.typed), !user.isKept(typed) else { return alone }
		// « yo esta », « tu etait »: the accent the words around give back makes the verb, which then agrees.
		let accented = alone.flatMap { $0.kind == .accent ? letters.toLower(Units($0.text.utf16)) : nil } ?? typed
		guard let agreed = agreeing(context, accented, next: next, beyond: beyond, strength)
			?? (accented == typed ? nil : agreeing(context, typed, next: next, beyond: beyond, strength))
		else { return alone }
		guard let alone, let lower = letters.toLower(Units(alone.text.utf16)) else { return alone ?? agreed }
		// « on es voit » is « les », that stands before the verb.
		if languages.contains(where: { conjugations.isBetween($0, lower) }) { return alone }
		let tellsMore = alone.kind == .accent ? !isMixed(context.typed, lower) : agreed.isFirm
		return agreed.isSure || tellsMore || Units(agreed.text.utf16) == lower ? agreed : alone
	}

	/// Whether the language names two words as mixed up: « a » and « à » tell nothing of a person.
	private func isMixed(_ typed: Units, _ other: Units) -> Bool {
		letters.toLower(typed).map { typed in languages.contains { homophones.mixed($0, typed).contains(other) } } ?? false
	}

	private func margin(_ reason: Conjugations.Reason) -> Margin {
		switch reason {
		case .conjugated: return marginConjugated
		case .opened: return marginOpened
		case .noun: return marginNoun
		case .called: return marginCalled
		case .gender: return marginGender
		}
	}

	/// The form of a verb that agrees with its subject (« tu a » is « tu as »), when it is likelier there.
	/// - Parameter typed: The verb, in lower case: the word of the context, or that word with its accents.
	private func agreeing(_ context: Context, _ typed: Units, next: Units?, beyond: Units?, _ strength: Strength) -> Correction? {
		// Only the next word tells that the subject was no question's: « tu as… », « as-tu ».
		guard grammar, let next, letters.shape(context.typed) == .lower else { return nil }
		var best: (shown: Units, gained: Int, agreement: Conjugations.Agreement)?
		for vocabulary in languages {
			guard let own = vocabulary.place(of: typed),
				let agreement = conjugations.agreeing(vocabulary, context, typed, next: next)
					?? genders.agreeing(vocabulary, context, typed, next: next),
				let word = vocabulary.place(of: agreement.form)
			else { continue }
			let place = judged(
				vocabulary, context, user.after(context.second), next: next, beyond: beyond, countsUse: !isListed(typed)
			)
			let gained = score(place, word) - score(place, own)
			if gained >= margin(agreement.reason)[vocabulary, strength], gained > best?.gained ?? Int.min {
				best = (vocabulary.shown(word), gained, agreement)
			}
		}
		return best.map { Correction(text: WordEngine.text($0.shown), kind: .grammar, isSure: $0.agreement.isSure, isFirm: $0.agreement.isFirm) }
	}

	/// What the words around say of a word, before its verb is made to agree with its subject.
	private func judgedAlone(
		_ context: Context, next: Units?, beyond: Units?, _ strength: Strength, touches: [Touch]?, strays: [Stray]
	) -> Correction? {
		let shape = letters.shape(context.typed)
		guard let typed = letters.toLower(context.typed), !typed.isEmpty else { return nil }
		precondition(touches.map { $0.count == typed.count } ?? true, "one touch for each letter")
		if let whole = shorthand(context, typed, shape) { return whole }
		// « A » alone starts a sentence more often than it is an initial.
		if typed.count == 1, next == nil { return nil }
		// A capital inside a sentence is a name, but in a language that writes every noun with one.
		let isInside = shape == .title && !context.startsSentence
		if shape == .mixed || (isInside && capitalNouns == nil) { return nil }
		let learnedAfter = user.after(context.second)
		let isListed = isListed(typed)
		let places = languages.map { judged($0, context, learnedAfter, next: next, beyond: beyond, countsUse: !isListed) }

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
			let margins = isBrief ? accentBriefMargin : next == nil ? accentAloneMargin : accentMargin
			let late = { [self] in beyond == nil ? 0 : marginBeyond[$0, strength] }
			accented = withAccents(places, typed, hasty: isBrief && next == nil ? strength : nil, late: late) { margins[$0, strength] }
				.flatMap { isCapital($0, isInside) ? $0 : nil }
		}
		let isLeft = typed.count < minWordLength || (isKnown && isRight(typed, shape))
			|| (isInside && (typed.count < capitalNouns! || isPossessive(typed)))
			// Short capitals are initials more often than a mistake.
			|| shape == .upper
		if let accented, isKnown, typed.count > 1, next != nil, shape == .lower {
			// « tu mange » is « tu manges » rather than « mangé »: the accents are not the only ending left out.
			let form = outOfPlace(places, context, typed, next, isLate: beyond != nil, touches, strength)
			if let form, isLikelierForm(places, form.text, than: accented, strength) { return form }
		}
		if let accented, isKnown || isLeft { return made(accented, .accent) }
		if user.isKept(typed) { return nil }
		if isLeft {
			let isDoubtful = isKnown && next != nil && shape == .lower && !names.contains(typed)
				&& (isListed || !user.knows(typed))
			return isDoubtful ? outOfPlace(places, context, typed, next, isLate: beyond != nil, touches, strength) : nil
		}

		if isSound(typed) { return nil }
		var contest = repeated(places, typed, shape, touches)
		if contest.best?.kind == nil {
			contest = mistaken(places, context, typed, shape, touches, strays, isAlone: isBrief && next == nil)
			let once = isInside || isBrief ? nil : withoutRepeat(typed)
			let isFar = contest.isFar && contest.best?.kind == .edit
			let least = isFar ? next == nil ? minScoreFar : minScoreFarBefore : minScore
			let isFound = contest.best.map { $0.kind != nil && $0.score >= least } ?? false
			let margin = margin(typed, isFar: isFar, isAlone: next == nil, isBlind: touches == nil)[strength]
			let isHalf = isFound && typed.count > minLengthAccent + 1 && contest.best?.word == once
			// The accents alone, or two words that an apostrophe joins, are no guess between two.
			let isSure = !isBrief && ((contest.best?.kind == .accent && accented != nil)
				|| (contest.best?.kind == .split && contest.best!.word.contains(Letters.apostrophe)))
			if !isFound || (contest.isClose(margin / (isHalf ? 2 : 1)) && !isSure) {
				if let accented, !isBrief { return made(accented, .accent) }
				return isFound ? nil : once.map { made($0, .edit) }
			}
		}
		guard let best = contest.best, let kind = best.kind, isCapital(best.shown, isInside) else { return nil }
		let made = made(best.shown, kind)
		return losesComma(typed, best.word, next) ? Correction(text: made.text + ",", kind: kind) : made
	}

	/// The word a short one written alone always stands for, with its capital at the start of a sentence: « u » is
	/// « you ». Only while the text is in that language: « u » means nothing in French, but it is no « you ».
	private func shorthand(_ context: Context, _ typed: Units, _ shape: Shape) -> Correction? {
		if shape == .mixed || user.isKept(typed) { return nil }
		for vocabulary in languages {
			guard let whole = shorthands[vocabulary.language]?[typed],
				languages.count < 2 || behind(vocabulary, context) <= 0
			else { continue }
			let written = shape != .lower || context.takesCapital ? letters.write(whole, .title) : whole
			return written == context.typed ? nil : Correction(text: WordEngine.text(written), kind: .edit)
		}
		return nil
	}

	/// Whether the last letter is the comma a finger missed: « ouik je » is « oui, je » where « k » is beside « , ». A
	/// letter beside the one before it was only brushed, and before another sign no comma was meant.
	private func losesComma(_ typed: Units, _ word: Units, _ next: Units?) -> Bool {
		guard next != Context.start, next != Context.break, let hit = typed.last, typed.dropLast().elementsEqual(word) else {
			return false
		}
		let before = typed[typed.count - 2]
		return hit != before && !neighbours.touching(hit, before) && neighbours.touching(hit, WordEngine.comma)
	}

	/// The one word that a space cut in two (« bon jour », « impor tant »), or stands in for a letter just above the space
	/// bar (« pou oir » is « pouvoir »), or nil: it takes the place of the word typed and of the one before it.
	/// To ask only when a space alone parts them: a dash is there on purpose.
	/// - Parameters:
	///   - context: The word just typed, after the one it may belong to.
	///   - next: As `correct` is told it.
	public func join(_ context: Context, next: Units? = nil, _ strength: Strength) -> Correction? {
		offered(joinAny(context, next: next, strength), typed: context.typed)
	}

	private func joinAny(_ context: Context, next: Units?, _ strength: Strength) -> Correction? {
		let start = context.second
		guard let end = letters.toLower(context.typed), !end.isEmpty, letters.shape(context.typed) == .lower, context.followsWord,
			!end.contains(Letters.apostrophe), !start.contains(Letters.apostrophe), start.count + end.count >= minLengthJoined,
			![start, end].contains(where: { user.isKept($0) || isOwn($0) || names.contains($0) })
		else { return nil }
		let before = context.ofPrevious
		let learnedAfter = user.after(before.second)
		// The two words in the language that says the most for them.
		let apart = languages.map { vocabulary in
			let place = judged(vocabulary, before, learnedAfter, next: next, countsUse: false)
			let first = vocabulary.place(of: start).map { score(followed(place, by: end), $0) } ?? strangerScore(start)
			let second = vocabulary.place(of: end).map { score(after(place, before, start), $0) } ?? strangerScore(end)
			return first + second - WordEngine.certainScore
		}.max()!
		let costHit = isListed(start) ? costs.spaceHit : costs.neighbour
		var best: (shown: Units, gained: Int)?
		for vocabulary in languages {
			let place = judged(vocabulary, before, learnedAfter, next: next, countsUse: false)
			/// Whether the two words are one in this language, which becomes the best one if it says more.
			func compare(_ whole: Units, _ cost: Int) -> Bool {
				guard let joined = vocabulary.place(of: whole), !vocabulary.isOnlyName(whole) else { return false }
				let gained = score(place, joined) - cost - apart
				guard gained >= marginJoined[vocabulary, strength] else { return false }
				if gained > best?.gained ?? 0 { best = (vocabulary.shown(joined), gained) }
				return true
			}
			if compare(start + end, 0) { continue }
			for missed in neighbours.around(WordEngine.space[0]) { _ = compare(start + [missed] + end, costHit) }
		}
		return best.map { Correction(text: WordEngine.text($0.shown), kind: .join) }
	}

	// ======= A sign in the place of a letter =======

	/// The signs that end a word, which is then seldom cut short.
	private static let ends = Set(".,;:!?…)»\"".utf16)
	private static let straightApostrophe: UInt16 = 0x27
	private static let dot: UInt16 = 0x2E
	private static let comma: UInt16 = 0x2C

	private static func isApostrophe(_ c: UInt16) -> Bool { c == straightApostrophe || c == Letters.apostrophe }

	/// Whether a character is a part of a word.
	private static func isWritten(_ c: UInt16) -> Bool { Context.isLetter(c) || isApostrophe(c) }

	/// A space where a line may break: what stands around the others is one piece of text.
	private static func isGap(_ c: UInt16) -> Bool {
		guard let scalar = Unicode.Scalar(c), ![0xA0, 0x2007, 0x202F].contains(c) else { return false }
		return scalar.properties.isWhitespace && c != 0x85
	}

	private func context(_ text: some Sequence<UInt16>) -> Context {
		Context(before: String(decoding: Units(text), as: UTF16.self), signs: signs, letters: letters)
	}

	/// Where the sign that may stand in the place of a letter is: the only character that is no letter, or an apostrophe
	/// that joins no two words.
	private func lost(in token: Units, after text: ArraySlice<UInt16>) -> Int? {
		let signs = token.indices.filter { !WordEngine.isWritten(token[$0]) }
		if signs.count == 1 { return signs[0] }
		guard let mark = token.lastIndex(where: WordEngine.isApostrophe), !token[..<mark].contains(token[mark]) else { return nil }
		// « pou' » is « pour », and « g'and » is « grand »: no word stands on both sides of it.
		let whole = letters.toLower(context(text + token).typed)
		let isAlone = whole.map { $0.contains(Letters.apostrophe) && !knows($0) } ?? false
		return mark == 0 || isAlone ? mark : nil
	}

	/// What letters and one sign or digit among them should have been when the finger missed a letter for the sign's key:
	/// « ;e » is « Je » where « ; » is beside « j »; or nil. To ask before `correct`, for what stands since the last space.
	/// - Parameters:
	///   - before: The text before the cursor, up to the last character of these.
	///   - next: As `correct` is told it.
	///   - touches: As `correct` is told them, for each character since the last space.
	/// - Returns: All that stands since the last space, written right.
	public func mend(_ before: String, next: Units? = nil, _ strength: Strength, touches: [Touch]? = nil) -> Correction? {
		offered(mendAny(before, next: next, strength, touches: touches), typed: [])
	}

	private func mendAny(_ before: String, next: Units?, _ strength: Strength, touches: [Touch]?) -> Correction? {
		let text = Units(before.utf16)
		let start = text.lastIndex(where: WordEngine.isGap).map { $0 + 1 } ?? 0
		let token = Units(text[start...])
		precondition(touches.map { $0.count == token.count } ?? true, "one touch for each character")
		guard token.count > 1, let at = lost(in: token, after: text[..<start]) else { return nil }
		let sign = token[at]
		// « word, » ends with a sign that was meant, unless what it leaves is no word: « bonjou. ».
		if at == token.count - 1, WordEngine.ends.contains(sign) {
			guard let left = letters.toLower(context(text.dropLast()).typed), !left.isEmpty, !knows(left) else { return nil }
		}
		// « M. », « J. »: a letter and its dot are an initial.
		if token.count == 2, token[1] == WordEngine.dot { return nil }
		// « :s » is a smiley, and « ;e » says nothing before the word after it.
		let isAlone = next == nil || next == Context.start || next == Context.break
		if token.count < minLengthAccent, isAlone { return nil }
		// « TO.JOURS » wants a capital; the only one of « .N » tells nothing.
		let written: Shape = token.count > 2 && letters.shape(token) == .upper ? .upper : .lower
		let plain = neighbours.plain(sign)
		var contest = Contest()
		for letter in neighbours.around(sign) where WordEngine.isWritten(letter) && !(at == 0 && WordEngine.isApostrophe(letter)) {
			let mended = token[..<at] + letters.write([letter], written) + token[(at + 1)...]
			compareMended(text[..<start], Units(mended), next, cost(plain, letter, touches?[at]), &contest)
		}
		let meant = apart(text, start + at, next)
		guard let best = contest.best, let kind = best.kind, best.score >= minScore,
			best.score - max(0, meant ?? 0) >= marginSign[strength], !contest.isClose(marginSign[strength])
		else { return nil }
		let isShifted = plain != sign && !WordEngine.isApostrophe(sign)
		let isCapital = at == 0 && (isShifted || context(text[..<start]).takesCapital)
		return Correction(text: WordEngine.text(isCapital ? letters.write(best.shown, .title) : best.shown), kind: kind)
	}

	/// How likely the sign was meant, both sides of it being words: « fin,il »; nil when they are none.
	private func apart(_ text: Units, _ at: Int, _ next: Units?) -> Int? {
		let after = context(text)
		guard let left = letters.toLower(Units(text[..<at].reversed().prefix(while: Context.isLetter).reversed())),
			let right = letters.toLower(after.typed)
		else { return WordEngine.certainScore }
		return languages.compactMap { vocabulary in
			let (first, second) = (vocabulary.place(of: left), vocabulary.place(of: right))
			if (first == nil && !left.isEmpty) || (second == nil && !right.isEmpty) { return nil }
			let one = first.map(vocabulary.alone) ?? WordEngine.certainScore
			let two = second.map { score(judged(vocabulary, after, [:], next: next, countsUse: true), $0) }
			return one + (two ?? WordEngine.certainScore) - WordEngine.certainScore
		}.max()
	}

	/// Adds to a contest the words that a text ends with, once a letter stands where the sign was.
	private func compareMended(
		_ text: ArraySlice<UInt16>, _ token: Units, _ next: Units?, _ cost: Int, _ contest: inout Contest
	) {
		let context = context(text + token)
		let shape = letters.shape(context.typed)
		guard let typed = letters.toLower(context.typed), !typed.isEmpty, shape != .mixed else { return }
		// « m/s » is no « m’s ».
		if typed.count == 1, WordEngine.isApostrophe(token[token.count - 2]) { return }
		let head = Units(token.dropLast(context.typed.count))
		for vocabulary in languages {
			let place = judged(vocabulary, context, [:], next: next, countsUse: true)
			for i in vocabulary.folds(equalTo: letters.fold(typed)) {
				let word = vocabulary.placeAtFold(i)
				let meant = vocabulary.word(word)
				if typed.contains(Letters.apostrophe) ? typed != meant : !letters.keepsAccents(typed, meant) { continue }
				let shown = head + letters.write(vocabulary.shown(word), shape)
				add(shown, shown, .edit, score(place, word) - cost, to: &contest)
			}
		}
	}

	/// What a word no text shows scores: much less when no dictionary has it either.
	private func strangerScore(_ word: Units) -> Int { knows(word) ? minScore : 0 }

	/// Which margin a word that does not exist needs, by its length and while neither the next word nor the fingers
	/// tell more.
	private func margin(_ typed: Units, isFar: Bool, isAlone: Bool, isBlind: Bool) -> Margin {
		if typed.count < minLengthAccent { return isAlone ? marginBriefAlone : marginBrief }
		if !isAlone { return margin }
		return isFar ? marginFar : isBlind && typed.count == minLengthAccent ? marginShortAlone : margin
	}

	/// The words a hand writes one for the other, by how much proof they need.
	private enum Alike: CaseIterable {
		/// Elided: an apostrophe left out wrote another word, « elle ma dit ».
		case mixed, elided, told, bound, agreed, grouped, homophone, chosen

		/// Whether they are forms of one word.
		var areForms: Bool { self != .mixed && self != .elided }

		/// The rule of grammar that makes them, or nil.
		var rule: Homophones.Binding? {
			switch self {
			case .told: return .told
			case .bound: return .bound
			case .agreed: return .agreed
			case .grouped: return .grouped
			case .mixed, .elided, .homophone, .chosen: return nil
			}
		}
	}

	private func margin(_ alike: Alike) -> Margin {
		switch alike {
		case .mixed: return marginMixed
		case .elided: return marginElided
		case .told: return marginTold
		case .grouped: return marginGrouped
		case .bound: return marginBound
		case .agreed: return marginAgreed
		case .homophone: return marginHomophone
		case .chosen: return marginChosen
		}
	}

	/// The likeliest word of a language that a hand writes for this one.
	private func likeliest(_ alike: Alike, _ place: Place, _ context: Context, _ typed: Units) -> Contest {
		let vocabulary = place.vocabulary
		var contest = Contest()
		var others: Set<Units> = []
		switch alike {
		case .mixed: others = homophones.mixed(vocabulary, typed)
		case .elided: compareElided(place, context, typed, &contest)
		case .told, .bound, .agreed, .grouped:
			if let rule = alike.rule, typed.count >= minLengthAccent {
				others = homophones.after(context, rule, vocabulary, typed)
			}
		case .homophone: others = homophones.endings(vocabulary, typed)
		case .chosen: others = homophones.chosen(vocabulary, typed)
		}
		compare(place, typed, others, areForms: alike.areForms, &contest)
		return contest
	}

	/// Compares words of a language, but one that only lacks the accents of the typed one.
	private func compare(
		_ place: Place, _ typed: Units, _ words: Set<Units>, areForms: Bool, _ contest: inout some Answers
	) {
		// An accent is never typed by mistake: « là » is not « la ».
		let plain = letters.fold(typed).map(UInt16.init)
		for other in words where other != plain {
			let word = place.vocabulary.place(of: other)!
			let score = areForms ? scoreAsForm(place, word) : score(place, word)
			add(other, place.vocabulary.shown(word), .edit, score, to: &contest)
		}
	}

	/// A word that exists, but that both its neighbors deny: « je pense que sa va » is « ça va ».
	private func outOfPlace(
		_ places: [Place], _ context: Context, _ typed: Units, _ next: Units?, isLate: Bool, _ touches: [Touch]?,
		_ strength: Strength
	) -> Correction? {
		/// What a word left alone so far needs besides, once two words stand after it.
		func late(_ vocabulary: Vocabulary) -> Int { isLate ? marginBeyond[vocabulary, strength] : 0 }
		// The rules alone tell that a word is right, however seldom it is written: « il faut que je voie ».
		let isRight = grammar && places.contains {
			conjugations.isSettled($0.vocabulary, context, typed, next: next)
				|| homophones.agreesWithObject($0.vocabulary, context, typed)
		}
		if isRight { return nil }
		var contest = Contest()
		for place in places { compareEdits(place, typed, false, touches, &contest) }
		let itself = places.compactMap { place in place.vocabulary.place(of: typed).map { (place, $0) } }
		if itself.isEmpty, guards.contains(where: { isOtherSpelling($0, typed) }) { return nil }
		// A dictionary may list a word no text shows (« je ne dais pas »).
		let own = itself.map { score($0, $1) }.max() ?? strangerScore(typed)
		let ownForm = itself.map { scoreAsForm($0, $1) }.max() ?? own
		let least = max(own, contest.best.map { $0.score - homophoneAhead } ?? own)
		// « elle a continue » lacks an accent: it is not « continu ».
		var accented = Contest()
		for place in places { compareAccents(place, typed, letters.fold(typed), &accented) }
		// « que je voie » asks for more proof than « voie » alone: the rules find it right.
		let isKept = grammar && places.contains { conjugations.agrees($0.vocabulary, context, typed, next: next) }
		for alike in Alike.allCases where grammar || alike.rule == nil {
			var heard = Contest()
			for place in places {
				guard let found = likeliest(alike, place, context, typed).best,
					found.score - (alike.areForms ? ownForm : own) >= margin(alike)[place.vocabulary, strength] + late(place.vocabulary)
						+ (alike.areForms && isKept ? marginKept[place.vocabulary, strength] : 0)
				else { continue }
				let score = alike.areForms ? score(place, place.vocabulary.place(of: found.word)!) : found.score
				add(found.word, found.shown, found.kind, score, to: &heard)
			}
			// What a subject and its verb leave alone need not be likelier than the word typed: « elle est parti ».
			if let best = heard.best, let kind = best.kind, alike == .told ? accented.best == nil : best.score >= least {
				return Correction(text: WordEngine.text(best.shown), kind: kind)
			}
		}
		// « tu es à » is a sentence cut short more often than « tu es là ».
		if typed.count == 1, next == Context.start { return nil }
		guard let best = contest.best, let kind = best.kind, !contest.isClose(margin[strength]),
			let real = self.least(marginReal, places, best.word, strength),
			let beyond = self.least(marginBeyond, places, best.word, strength), best.score - own >= real + (isLate ? beyond : 0)
		else { return nil }
		return Correction(text: WordEngine.text(best.shown), kind: kind)
	}

	/// Whether a form of a word is likelier than the word with its accents, by enough.
	private func isLikelierForm(_ places: [Place], _ text: String, than accented: Units, _ strength: Strength) -> Bool {
		func score(_ shown: Units) -> Int? {
			letters.toLower(shown).flatMap { word in
				places.compactMap { place in place.vocabulary.place(of: word).map { scoreAsForm(place, $0) } }.max()
			}
		}
		let shown = Units(text.utf16)
		guard let form = score(shown), let margin = letters.toLower(shown).flatMap({ least(marginForm, places, $0, strength) }) else {
			return false
		}
		return score(accented).map { form > $0 + margin } ?? true
	}

	/// The least of a margin among the languages that have a word.
	private func least(_ margin: Margin, _ places: [Place], _ word: Units, _ strength: Strength) -> Int? {
		places.filter { $0.vocabulary.place(of: word) != nil }.map { margin[$0.vocabulary, strength] }.min()
	}

	/// What a word that does not exist could be: a mistake away, then two words, then two mistakes away.
	/// - Parameter isAlone: Whether it is short and no next word tells more yet.
	private func mistaken(
		_ places: [Place], _ context: Context, _ typed: Units, _ shape: Shape, _ touches: [Touch]?,
		_ strays: [Stray], isAlone: Bool
	) -> Contest {
		let isBrief = typed.count < minLengthAccent
		let plain = letters.fold(typed)
		var contest = Contest()
		if isAlone { contest.refused = plain }
		for place in places {
			if !isAlone { compareSameLetters(place, plain, &contest) }
			compareEdits(place, typed, shape != .lower, touches, &contest)
			for stray in strays { compareStray(place, context, typed, stray, &contest) }
			if !isBrief { compareSounds(place, plain, shape != .lower, &contest) }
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
			compareDistant(place, typed, touches, shape == .lower && typed.count >= minLengthTwo ? 2 : 1, &contest)
		}
		return contest
	}

	/// The words with one more letter, or a space, where a finger touched a key that writes none.
	private func compareStray(_ place: Place, _ context: Context, _ typed: Units, _ stray: Stray, _ contest: inout Contest) {
		guard stray.at <= typed.count, let erased = letters.toLower(stray.erased) else { return }
		let vocabulary = place.vocabulary
		if neighbours.isBesideSpaceBar(stray.x, stray.y), let first = vocabulary.place(of: Units(typed[..<stray.at])),
			let second = vocabulary.place(of: Units(typed[stray.at...]))
		{
			split(place, context, first, second, glued[vocabulary.language]!, gain: costs.strayGain, &contest)
		}
		for letter in vocabulary.alphabet {
			// An accented letter without a key of its own is held on the plain one.
			let square = neighbours.square(from: letter, stray.x, stray.y)
				?? letters.fold([letter]).first.flatMap { neighbours.square(from: UInt16($0), stray.x, stray.y) }
			guard let square, square <= Stray.reach else { continue }
			guard let word = vocabulary.place(of: Units(typed[..<stray.at] + erased + [letter] + typed[stray.at...])),
				!vocabulary.isOnlyName(vocabulary.word(word))
			else { continue }
			let gained = costs.strayGain - WordEngine.rounded(square * Float(costs.touchSquare))
			add(vocabulary.word(word), vocabulary.shown(word), .edit, score(place, word) + gained, to: &contest)
		}
	}

	/// A word whose apostrophe joins no two words: « aujourd’hiu ».
	private func joined(_ places: [Place], _ typed: Units, _ shape: Shape, _ strength: Strength) -> Correction? {
		var contest = Contest()
		for place in places { compareDistant(place, typed, nil, 2, &contest) }
		guard let best = contest.best, let kind = best.kind, best.score >= minScore, !contest.isClose(marginFar[strength]),
			best.word.dropFirst().contains(Letters.apostrophe), best.word.first != Letters.apostrophe
		else { return nil }
		return Correction(text: WordEngine.text(letters.write(best.shown, shape)), kind: kind)
	}

	private func compareDistant(
		_ place: Place, _ typed: Units, _ touches: [Touch]?, _ mistakes: Int, _ contest: inout Contest
	) {
		let vocabulary = place.vocabulary
		let plain = letters.fold(typed)
		// A letter that folds into two has no touch of its own.
		let fell = touches?.count == plain.count ? touches : nil
		let distant = Distant(
			plain, mistakes: mistakes, near: neighbours,
			costs: .init(doubled: costs.doubled, swapped: costs.swapped, missing: costs.missing, added: costs.added),
			slip: { cost(UInt16($0), UInt16($1), fell?[$2]) }, brushed: { brushed(UInt16($0), UInt16($1), fell?[$2]) })
		for (word, cost) in distant.find(vocabulary) {
			let text = vocabulary.word(word)
			if vocabulary.isOnlyName(text) { continue }
			let both = cost + (place.isFollowed ? costs.secondBefore : costs.second)
			add(text, vocabulary.shown(word), .edit, score(place, word) - both, to: &contest)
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
						add(shorter, vocabulary.shown(word), .edit, score(place, word) - left, to: &contest)
					} else if vocabulary.knows(shorter) {
						add(shorter, shorter, .edit, 0, to: &contest)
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
	/// - Parameters:
	///   - hasty: For a short word that nothing follows yet: how often to correct one the words before explain alone.
	///   - late: What it needs besides, for a word left alone so far.
	private func withAccents(
		_ places: [Place], _ typed: Units, hasty: Strength? = nil, late: (Vocabulary) -> Int = { _ in 0 },
		margin: (Vocabulary) -> Int
	) -> Units? {
		if names.contains(typed) || user.isKept(typed) { return nil }
		let plain = letters.fold(typed)
		var contest = Contest()
		for place in places { compareAccents(place, typed, plain, &contest) }
		guard let best = contest.best else { return nil }
		let common = languages.map { WordEngine.alone($0, best.word) }.max()!
		for vocabulary in guards where vocabulary.knows(typed) {
			guard let place = places.first(where: { $0.vocabulary === vocabulary }) else {
				if common < WordEngine.alone(vocabulary, typed) - foreignAccent { return nil }
				continue
			}
			// A rare word with no known frequency (« anticipe ») cannot be weighed: it is left alone, but beside a usual one
			// of another language (« derriere » is an English word too).
			guard let itself = vocabulary.place(of: typed) else {
				if common >= usual, !vocabulary.knows(best.word) { continue }
				return nil
			}
			// « voila » is written now and then; « voilà » is what is meant nearly every time.
			let least = hasty != nil ? seldomBrief[vocabulary.language] : seldomBare
			let isSeldom = typed == plain.map(UInt16.init) && least.map { common - vocabulary.alone(itself) >= $0 } ?? false
			// « c’est a » is « à » at once when the words before leave no doubt, by far.
			let margin = isSeldom ? margin(vocabulary) : hasty.map { accentBriefAloneMargin[vocabulary, $0] } ?? margin(vocabulary)
			let asked = !vocabulary.knows(best.word) ? 0 : isSeldom ? margin / 2 : margin
			if best.score - score(place, itself) < asked + late(vocabulary) { return nil }
		}
		return best.shown
	}

	/// The words that differ from the typed one by the accents left out.
	private func compareAccents(_ place: Place, _ typed: Units, _ plain: [UInt8], _ contest: inout some Answers) {
		let vocabulary = place.vocabulary
		for i in vocabulary.folds(equalTo: plain) {
			let word = vocabulary.placeAtFold(i)
			let accented = vocabulary.word(word)
			guard accented.count == typed.count, accented != typed, letters.keepsAccents(typed, accented) else { continue }
			add(accented, vocabulary.shown(word), .accent, score(place, word), to: &contest)
		}
		guard let listed = vocabulary.accented(plain), listed != typed, vocabulary.place(of: listed) == nil,
			letters.keepsAccents(typed, listed)
		else { return }
		add(listed, listed, .accent, 0, to: &contest)
	}

	/// Whether a spelling is a word without its accents, and no word by itself in a language the user writes.
	public func lacksAccents(_ lower: Units) -> Bool {
		withAccents(places(Context([], Context.break, []), [:]), lower) { _ in WordEngine.certainScore } != nil
	}

	/// The words that differ by accents or an apostrophe alone.
	private func compareSameLetters(_ place: Place, _ plain: [UInt8], _ contest: inout some Answers) {
		let vocabulary = place.vocabulary
		for i in vocabulary.folds(equalTo: plain) {
			let word = vocabulary.placeAtFold(i)
			add(vocabulary.word(word), vocabulary.shown(word), .accent, score(place, word), to: &contest)
		}
	}

	/// The user may have stopped before the end of a longer word: that answer competes, and changes nothing.
	private func compareUnfinished(_ place: Place, _ typed: Units, _ contest: inout Contest) {
		let vocabulary = place.vocabulary
		let start = letters.fold(typed)
		let longer = vocabulary.folds(startingWith: start).dropFirst(vocabulary.folds(equalTo: start).count)
		guard var best = longer.first else { return }
		for i in longer where vocabulary.aloneAtFold(i) > vocabulary.aloneAtFold(best) { best = i }
		add(typed, typed, nil, score(place, vocabulary.placeAtFold(best)) - costs.unfinished, to: &contest)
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
			// A name is written with its capital: a word without one is no mistake for it. One with a capital may be
			// another name, which no list has.
			if !capital, vocabulary.isOnlyName(word) { continue }
			if isBareHead(vocabulary, known) {
				// No answer, but a doubt: « ll » may be « l’ » as well as « il ».
				add(typed, typed, nil, score(place, known) - cost, to: &contest)
				continue
			}
			if let refused = contest.refused, letters.fold(word) == refused { continue }
			let unlisted = isName(vocabulary, known, capital) ? costs.name : 0
			add(word, vocabulary.shown(known), .edit, score(place, known) - cost - unlisted, to: &contest)
		}
	}

	/// Whether a word typed with a capital could be this name; where every noun has one, a capital tells nothing.
	private func isName(_ vocabulary: Vocabulary, _ word: Int, _ capital: Bool) -> Bool {
		capital && capitalNouns == nil && letters.shape(vocabulary.shown(word)) == .title
	}

	/// Whether these letters are only the start of another word most of the time: « qu » is « qu’ ».
	private func isBareHead(_ vocabulary: Vocabulary, _ word: Int) -> Bool {
		vocabulary.place(of: vocabulary.word(word) + [Letters.apostrophe]).map {
			vocabulary.alone($0) > vocabulary.alone(word)
		} ?? false
	}

	/// The words that sound like these letters: « restorant », « farmacie ».
	private func compareSounds(_ place: Place, _ plain: [UInt8], _ capital: Bool, _ contest: inout Contest) {
		let vocabulary = place.vocabulary
		// « daß » is « dass », not « das »: these letters are a word already but for its accents.
		if !vocabulary.folds(equalTo: plain).isEmpty { return }
		for pair in sounds[vocabulary.language]! {
			for (heard, written) in [(pair[0], pair[1]), (pair[1], pair[0])] {
				for at in plain.indices where plain[at...].starts(with: heard) {
					let meant = Array(plain[..<at]) + written + Array(plain[(at + heard.count)...])
					for i in vocabulary.folds(equalTo: meant) {
						let word = vocabulary.placeAtFold(i)
						if isName(vocabulary, word, capital) || (!capital && vocabulary.isOnlyName(vocabulary.word(word))) { continue }
						add(vocabulary.word(word), vocabulary.shown(word), .edit, score(place, word) - costs.sound, to: &contest)
					}
				}
			}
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

	/// What these letters write with an apostrophe: two words it joins, or one that holds it (« theres »).
	private func compareElided(_ place: Place, _ context: Context, _ typed: Units, _ contest: inout Contest) {
		let vocabulary = place.vocabulary
		for i in vocabulary.folds(equalTo: letters.fold(typed)) {
			let word = vocabulary.placeAtFold(i)
			let held = vocabulary.word(word)
			if held.contains(Letters.apostrophe) {
				add(held, vocabulary.shown(word), .accent, score(place, word), to: &contest)
			}
		}
		for cut in 1..<max(1, typed.count) {
			split(place, context, typed[..<cut] + [Letters.apostrophe], Units(typed[cut...]), nil, &contest)
		}
	}

	/// - Parameter parting: What the missing space needs; nil when an apostrophe joins the two words.
	private func split(
		_ place: Place, _ context: Context, _ head: Units, _ tail: Units, _ parting: Parting?, _ contest: inout some Answers
	) {
		let vocabulary = place.vocabulary
		guard let first = vocabulary.place(of: head) else { return }
		if let second = vocabulary.place(of: tail), parting != nil || !vocabulary.isOnlyName(tail) {
			return split(place, context, first, second, parting, &contest)
		}
		if parting != nil { return }
		// « cetait », « lecole »: who leaves the apostrophe out leaves the accents out too, and « Ecole » is no word.
		for i in vocabulary.folds(equalTo: letters.fold(tail)) {
			let second = vocabulary.placeAtFold(i)
			if keepsAccents(tail, vocabulary, second) { split(place, context, first, second, parting, &contest) }
		}
	}

	/// - Parameter gain: What a touch beside the space bar tells; two words seldom written are then two all the same.
	private func split(
		_ place: Place, _ context: Context, _ first: Int, _ second: Int, _ parting: Parting?, gain: Int = 0,
		_ contest: inout some Answers
	) {
		let vocabulary = place.vocabulary
		let head = vocabulary.word(first)
		let tail = vocabulary.word(second)
		// « desue » is not « des UE »: initials are typed with their capitals.
		if tail.count > 1, letters.shape(vocabulary.shown(second)) == .upper { return }
		if let parting, gain == 0, min(vocabulary.alone(first), vocabulary.alone(second)) < parting.least { return }
		let both = score(followed(place, by: tail), first) + score(after(place, context, head), second)
		// Both scores are per billion: together they count that twice.
		let total = both - WordEngine.certainScore - (parting?.cost ?? costs.apostrophe) + gain
		let between = parting == nil ? [] : WordEngine.space
		add(head + between + tail, vocabulary.shown(first) + between + vocabulary.shown(second), .split, total, to: &contest)
	}
}
