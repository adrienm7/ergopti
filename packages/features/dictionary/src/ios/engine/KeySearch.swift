// packages/features/dictionary/src/ios/engine/KeySearch.swift

/// The words of a keyboard with several letters on each key: which ones its keys may have written, the likeliest first
/// for the text before. The rules are those of KeySearch.java.
///
/// Each key narrows the words already kept, among the words sorted without their accents: only what the new key adds is
/// looked for, and a key taken back costs nothing.
public final class KeySearch {
	/// A word the keys may have meant.
	public struct Found: Equatable, Sendable {
		/// As it is written, with an accent the keys did not tell and its own capital.
		public let text: String
		/// Whether the keys are its end, and not only its beginning.
		public let isWhole: Bool
		let score: Int

		/// The same word as the user writes it: « cœur » for « coeur ».
		public func written(_ text: String) -> Found { Found(text: text, isWhole: isWhole, score: score) }
	}

	/// One language, or what follows « l’ » in it: the words still possible after each key.
	private struct Track {
		let language: Int
		/// What stands before the word without its apostrophe key: « l’ », or nothing.
		let head: Units
		/// After each key, the runs of words kept.
		var kept: [[Range<Int>]]
	}

	/// The scores are ten times the logarithm of a share of a billion words: this is the score of all of them.
	private static let all = Limits.Score.whole
	private static let elided = Set("aeiouyh".utf8)

	private let letters: Letters
	private let languages: [Vocabulary]
	private let elisions: [[Units]]
	private let user: UserWords
	private let step, gain: Int
	/// As in WordEngine: how many words before tell the language, and the most another one loses.
	private let detected, unknown, maxForeign: Int
	private var keys: [Units] = []
	/// By the number of keys before them: what follows « l’ » starts one key later.
	private var tracks: [Track] = []

	public init(letters: Letters, rules: Rules, languages: [Vocabulary], user: UserWords) throws {
		(self.letters, self.languages, self.user) = (letters, languages, user)
		step = try rules.number("ranking.fallback_cost")
		gain = try rules.number("learning.gain")
		detected = try rules.number("detection.words")
		unknown = try rules.number("detection.unknown")
		maxForeign = try rules.number("detection.max_cost")
		elisions = try languages.map { try rules.list("languages.\($0.language).elisions").map { Units($0.utf16) } }
	}

	/// Forgets the keys: another word begins.
	public func clear() { (keys, tracks) = ([], []) }

	/// How many keys there are.
	public var count: Int { keys.count }

	/// One more key: the letters it may mean, in lower case; one with an accent means itself alone.
	public func add(_ group: String) {
		precondition(!group.isEmpty, "a key without a letter")
		let key = Units(group.utf16)
		let plain = letters.fold(key)
		if keys.isEmpty { tracks = languages.indices.map { track($0, []) } }
		for i in tracks.indices { narrow(&tracks[i], plain) }
		keys.append(key)
		for (language, heads) in elisions.enumerated() {
			for head in heads where head.count == keys.count && fits(head) { tracks.append(track(language, head + [Letters.apostrophe])) }
		}
	}

	private func track(_ language: Int, _ head: Units) -> Track {
		Track(language: language, head: head, kept: [[0..<languages[language].foldCount]])
	}

	private func narrow(_ track: inout Track, _ plain: [UInt8]) {
		let vocabulary = languages[track.language]
		let depth = track.kept.count - 1
		/// The first word of a run whose letter at this depth is not before this one; a word that ended comes before any.
		func first(_ run: Range<Int>, _ letter: Int) -> Int {
			var (low, high) = (run.lowerBound, run.upperBound)
			while low < high {
				let middle = (low + high) / 2
				let fold = vocabulary.fold(at: middle)
				if (fold.count == depth ? -1 : Int(fold[depth])) < letter { low = middle + 1 } else { high = middle }
			}
			return low
		}
		track.kept.append(track.kept[depth].flatMap { run in
			plain.map(Int.init).compactMap { letter in
				let start = first(run, letter)
				let end = first(start..<run.upperBound, letter + 1)
				return start == end ? nil : start..<end
			}
		})
	}

	/// Takes the last key back.
	public func remove() {
		guard !keys.isEmpty else { return }
		keys.removeLast()
		for i in tracks.indices { tracks[i].kept.removeLast() }
		tracks.removeAll { $0.kept.isEmpty }
		if keys.isEmpty { tracks = [] }
	}

	/// Whether these letters may be those of the keys, an apostrophe inside the word having none: « don’t ».
	private func fits(_ word: Units) -> Bool {
		var next = 0
		for letter in word where letter != Letters.apostrophe {
			if next == keys.count { break }
			let key = keys[next]
			next += 1
			let isExact = key.count == 1 && letters.isAccented(key[0])
			if !key.contains(isExact ? letter : plain(letter)) { return false }
		}
		return true
	}

	/// The letter without its accent; one that folds into two stands for its first.
	private func plain(_ letter: UInt16) -> UInt16 { letters.fold([letter]).first.map(UInt16.init) ?? letter }

	// ======= Words =======

	/// What stands before the word looked for, in one language.
	private struct Place {
		let pair, triple: Vocabulary.Followers?
	}

	/// What a word scores after the words before it.
	private func score(_ vocabulary: Vocabulary, _ word: Int, _ place: Place) -> Int {
		let lost = place.triple == nil ? 0 : step
		var best = vocabulary.alone(word) - step - lost
		if let known = place.pair?.score(of: word) { best = max(best, known - lost) }
		if let known = place.triple?.score(of: word) { best = max(best, known) }
		return user.extra(of: vocabulary.word(word)).map { best + gain + $0 } ?? best
	}

	/// The words the keys may have meant: the whole ones, best first, then the longer ones.
	/// - Parameters:
	///   - context: What stands before the word; the letters typed there are not read.
	///   - count: How many are wanted.
	public func words(_ context: Context, count: Int) -> [Found] {
		var best: [Units: Found] = [:]
		func keep(_ word: Units, _ found: Found) {
			if let known = best[word], known.score >= found.score { return }
			best[word] = found
		}
		let foreign = foreign(context)
		for track in tracks { collect(track, context, foreign[track.language], keep) }
		for text in user.all() {
			let word = Units(text.utf16)
			let length = letters.fold(word).count
			guard let extra = user.extra(of: word), length >= keys.count, fits(word) else { continue }
			keep(word, Found(text: text, isWhole: length == keys.count, score: gain + extra))
		}
		return Array(best.values.sorted { a, b in
			if a.isWhole != b.isWhole { return a.isWhole }
			return a.score != b.score ? a.score > b.score : a.text.utf16.lexicographicallyPrecedes(b.text.utf16)
		}.prefix(count))
	}

	/// How much less the words before look like each language than like the likeliest one.
	private func foreign(_ context: Context) -> [Int] {
		let words = context.earlier.suffix(detected)
		let totals = languages.map { language in
			words.reduce(0) { $0 + max(unknown, language.place(of: $1).map(language.alone) ?? unknown) }
		}
		return totals.map { min(maxForeign, totals.max()! - $0) }
	}

	private func collect(_ track: Track, _ context: Context, _ foreign: Int, _ keep: (Units, Found) -> Void) {
		let vocabulary = languages[track.language]
		var (first, second, before) = (context.first, context.second, -foreign)
		func place() -> Place {
			Place(pair: vocabulary.after(second), triple: first.isEmpty ? nil : vocabulary.after(first, second))
		}
		if !track.head.isEmpty {
			// « l’ » is a word of its own, and the next one follows it.
			guard let head = vocabulary.place(of: track.head) else { return }
			before += score(vocabulary, head, place()) - KeySearch.all
			(first, second) = (second, track.head)
		}
		let place = place()
		func take(_ found: Int, isWhole: Bool) {
			let word = vocabulary.word(found)
			guard track.head.isEmpty ? fits(word) : isElided(word) else { return }
			let text = String(decoding: track.head + vocabulary.shown(found), as: UTF16.self)
			keep(track.head + word, Found(text: text, isWhole: isWhole, score: before + score(vocabulary, found, place)))
		}
		let depth = track.kept.count - 1
		var longer: (place: Int, alone: Int)?
		for run in track.kept[depth] {
			var at = run.lowerBound
			while at < run.upperBound, vocabulary.fold(at: at).count == depth {
				take(vocabulary.placeAtFold(at), isWhole: true)
				at += 1
			}
			// Of the longer words, the likeliest one of each language: it shows where the keys lead.
			while at < run.upperBound {
				let alone = vocabulary.aloneAtFold(at)
				if alone > longer?.alone ?? -1 { longer = (vocabulary.placeAtFold(at), alone) }
				at += 1
			}
		}
		if let longer { take(longer.place, isWhole: false) }
	}

	/// Whether « l’ » can stand before a word: it begins with a vowel, or with the h that hides one.
	private func isElided(_ word: Units) -> Bool { word.first.map { KeySearch.elided.contains(UInt8(truncatingIfNeeded: plain($0))) } ?? false }
}
