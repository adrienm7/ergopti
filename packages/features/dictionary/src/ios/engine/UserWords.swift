// packages/features/dictionary/src/ios/engine/UserWords.swift

/// What the user's own typing teaches: words and pairs of words, on this device
/// only. The caller decides where the text of `save()` is kept, and calls `learn`
/// only in a field that allows it: never a password, never while learning is paused.
public final class UserWords {
	/// Marks, at the end of a saved line, a word whose correction was taken back.
	private static let kept = "kept"
	private static let doublingGain = 2
	private static let maxDoublings = 5

	private struct Use {
		var times = 0
		var last = 0
		/// Its correction was taken back.
		var kept = false

		/// Whether this one is forgotten before another.
		func isLess(than other: Use) -> Bool {
			times != other.times ? times < other.times : last < other.last
		}
	}

	private var words: [Units: Use] = [:]
	/// The words by their folded spelling, to find them by prefix.
	private var byFold: [(fold: [UInt8], word: Units)] = []
	private var pairs: [Units: [Units: Use]] = [:]
	private let letters: Letters
	private let maxEntries: Int
	private let maxLength: Int
	private var minTimes: Int
	private var pairCount = 0
	private var clock = 0

	public init(_ letters: Letters, _ rules: Rules) throws {
		self.letters = letters
		minTimes = try rules.number("learning.min_times")
		maxEntries = try rules.number("learning.max_entries")
		maxLength = try rules.number("learning.max_word_length")
	}

	/// How many times a word must be typed before it is offered; the user's choice.
	public func setMinTimes(_ times: Int) {
		precondition(times >= 1, "a word is typed at least once")
		minTimes = times
	}

	private func learnable(_ word: Units) -> Units? {
		letters.toLower(word).flatMap { $0.isEmpty || $0.count > maxLength ? nil : $0 }
	}

	private func position(_ fold: [UInt8], _ word: Units) -> Int {
		var low = 0
		var high = byFold.count
		while low < high {
			let middle = (low + high) / 2
			let entry = byFold[middle]
			let isBefore = entry.fold == fold
				? entry.word.lexicographicallyPrecedes(word) : entry.fold.lexicographicallyPrecedes(fold)
			if isBefore { low = middle + 1 } else { high = middle }
		}
		return low
	}

	private func used(_ use: Use?, atLeast least: Int = 0) -> Use {
		clock += 1
		var out = use ?? Use()
		out.times = max(out.times + 1, least)
		out.last = clock
		return out
	}

	private func set(_ word: Units, _ use: Use) {
		if words.updateValue(use, forKey: word) != nil { return }
		let fold = letters.fold(word)
		byFold.insert((fold, word), at: position(fold, word))
	}

	private func set(_ before: Units, _ word: Units, _ use: Use) {
		if pairs[before, default: [:]].updateValue(use, forKey: word) == nil { pairCount += 1 }
	}

	/// Remembers a finished word and the one before it.
	public func learn(_ context: Context, _ word: Units) {
		guard let lower = learnable(word) else { return }
		set(lower, used(words[lower]))
		let before = context.second
		if before != Context.start, before != Context.break, !before.isEmpty, before.count <= maxLength {
			set(before, lower, used(pairs[before]?[lower]))
		}
		while words.count + pairCount > maxEntries { dropLeastUsed() }
	}

	/// The user took back the correction of a word: it is a word from now on.
	public func keep(_ word: Units) {
		guard let lower = learnable(word) else { return }
		var use = used(words[lower], atLeast: minTimes)
		use.kept = true
		set(lower, use)
	}

	/// Whether a word may be learned: made of letters, and not too long.
	public func takes(_ word: Units) -> Bool { learnable(word) != nil }

	/// Whether the user took back the correction of this very spelling.
	public func isKept(_ lower: Units) -> Bool { words[lower]?.kept ?? false }

	/// Asked when too many are kept: there is one to drop.
	private func dropLeastUsed(pairsFirst: Bool = false) {
		var least: (before: Units?, word: Units, use: Use)?
		func weigh(_ before: Units?, _ word: Units, _ use: Use) {
			if let known = least, !use.isLess(than: known.use) { return }
			least = (before, word, use)
		}
		if !pairsFirst || pairCount == 0 { for (word, use) in words { weigh(nil, word, use) } }
		for (before, after) in pairs { for (word, use) in after { weigh(before, word, use) } }
		if let before = least!.before { dropPair(before, least!.word) } else { dropWord(least!.word) }
	}

	private func dropWord(_ word: Units) {
		guard words.removeValue(forKey: word) != nil else { return }
		byFold.remove(at: position(letters.fold(word), word))
	}

	/// - Parameter word: One that was seen after the other.
	private func dropPair(_ before: Units, _ word: Units) {
		pairs[before]![word] = nil
		pairCount -= 1
		if pairs[before]!.isEmpty { pairs.removeValue(forKey: before) }
	}

	/// Forgets a word and every pair it is in.
	public func forget(_ word: Units) {
		guard let lower = letters.toLower(word) else { return }
		dropWord(lower)
		pairCount -= pairs.removeValue(forKey: lower)?.count ?? 0
		for before in pairs.filter({ $0.value[lower] != nil }).keys { dropPair(before, lower) }
	}

	/// Forgets everything.
	public func clear() {
		words = [:]
		byFold = []
		pairs = [:]
		pairCount = 0
	}

	/// Every word remembered, for the user to read, in alphabetical order.
	public func all() -> [String] {
		words.keys.sorted { $0.lexicographicallyPrecedes($1) }.map(UserWords.text)
	}

	/// A word remembered: how many times it was typed, its place among all the uses, and whether its correction was taken back.
	public typealias Known = (word: String, times: Int, last: Int, isKept: Bool)

	/// Every word remembered, the most typed first.
	public func known() -> [Known] {
		words.map { (UserWords.text($0.key), $0.value.times, $0.value.last, $0.value.kept) }.sorted { ($0.times, $0.last) > ($1.times, $1.last) }
	}

	/// Makes a word known as if it had been typed that many times, whatever was known of it.
	public func restore(_ word: Units, times: Int, isKept: Bool) {
		precondition(times >= 1, "a known word was typed")
		guard let lower = learnable(word) else { return }
		clock += 1
		set(lower, Use(times: times, last: clock, kept: isKept))
		// A word asked for costs a pair before it costs another word.
		while words.count + pairCount > maxEntries { dropLeastUsed(pairsFirst: true) }
	}

	/// What frequent use adds to a gain, or nil when it is not learned yet.
	private func extra(_ use: Use?) -> Int? {
		guard let use, use.times >= minTimes else { return nil }
		var doublings = 0
		var n = use.times / minTimes
		while n > 1, doublings < UserWords.maxDoublings {
			doublings += 1
			n /= 2
		}
		return doublings * UserWords.doublingGain
	}

	/// Whether a word was typed often enough to be one.
	public func knows(_ lower: Units) -> Bool { extra(of: lower) != nil }

	/// What frequent use of a word adds, or nil when it is not learned yet.
	func extra(of lower: Units) -> Int? { extra(words[lower]) }

	/// The learned words that start with a folded prefix, each with what its use adds.
	func startingWith(_ prefix: [UInt8]) -> [Units: Int] {
		var out: [Units: Int] = [:]
		if prefix.isEmpty { return out }
		for entry in byFold[position(prefix, [])...].prefix(while: { $0.fold.starts(with: prefix) }) {
			out[entry.word] = extra(of: entry.word)
		}
		return out
	}

	/// The learned word typed most among those that go on with a lower-case one, accents aside; or nil.
	public func usual(from lower: Units) -> Units? {
		startingWith(letters.fold(lower)).keys.filter { $0.count > lower.count }.max { a, b in
			let (one, two) = (used(words[a]).times, used(words[b]).times)
			return one == two ? b.lexicographicallyPrecedes(a) : one < two
		}
	}

	/// The learned words that follow a word, each with what its use adds.
	func after(_ before: Units) -> [Units: Int] {
		pairs[before]?.compactMapValues(extra) ?? [:]
	}

	private static func text(_ word: Units) -> String { String(decoding: word, as: UTF16.self) }

	/// The memory as text, one word or pair per line: times, last use, words, and whether its correction was taken back.
	public func save() -> String {
		func line(_ use: Use, _ key: String) -> String {
			"\(use.times)\t\(use.last)\t\(key)\(use.kept ? "\t\(UserWords.kept)" : "")\n"
		}
		func sorted<Value>(_ table: [Units: Value]) -> [(key: Units, value: Value)] {
			table.sorted { $0.key.lexicographicallyPrecedes($1.key) }
		}
		var out = ""
		for (word, use) in sorted(words) { out += line(use, UserWords.text(word)) }
		for (before, after) in sorted(pairs) {
			for (word, use) in sorted(after) { out += line(use, "\(UserWords.text(before)) \(UserWords.text(word))") }
		}
		return out
	}

	/// Replaces the memory by a saved text.
	public func load(_ saved: String) throws {
		clear()
		clock = 0
		for line in saved.split(separator: "\n") {
			let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
			let isKept = fields.count == 4 && fields[3] == UserWords.kept
			guard fields.count == 3 || isKept, let times = Int(fields[0]), let last = Int(fields[1]) else {
				throw WordDataError("learned words: malformed line")
			}
			let use = Use(times: times, last: last, kept: isKept)
			let names = fields[2].split(separator: " ", maxSplits: 1).map { Units($0.utf16) }
			switch names.count {
			case 1: set(names[0], use)
			case 2: set(names[0], names[1], use)
			default: throw WordDataError("learned words: a line without a word")
			}
			clock = max(clock, last)
		}
	}
}
