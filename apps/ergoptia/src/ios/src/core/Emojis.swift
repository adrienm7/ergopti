// apps/ergoptia/src/ios/src/core/Emojis.swift

import Foundation

/// Every emoji of Unicode, with its name, its skin tones and the words that find it.
/// The words stay in their file, which iOS maps: a keyboard counts every megabyte it copies.
public struct Emojis: Sendable {
	public struct Emoji: Identifiable, Hashable, Sendable {
		public let id: String
		public let name: String
		/// The same emoji in each skin tone, none for most of them.
		public let tones: [String]
		/// Its place in the list, which is that of its line in the words.
		fileprivate let at: Int
	}

	public struct Group: Sendable {
		public let name: String
		public let emojis: [Emoji]
	}

	/// What the page of emojis says, which both phones share (emoji.json).
	public struct Texts: Decodable, Sendable {
		private struct Title: Decodable {
			let id: String
			let name: String
		}

		/// What most people write the most, in order.
		public let usual: [String]
		/// How each group of Unicode is called here.
		public let titles: [String: String]
		private let tones: [String]
		private static let firstTone: UInt32 = 0x1F3FB

		private enum Keys: CodingKey {
			case usual, groups, tones
		}

		public init(from decoder: Decoder) throws {
			let box = try decoder.container(keyedBy: Keys.self)
			usual = try box.decode(String.self, forKey: .usual).split(separator: " ").map(String.init)
			titles = Dictionary(uniqueKeysWithValues: try box.decode([Title].self, forKey: .groups).map { ($0.id, $0.name) })
			tones = try box.decode([String].self, forKey: .tones)
		}

		public init(json: Data) throws { self = try JSONDecoder().decode(Texts.self, from: json) }

		/// The name of an emoji as it is written, with its skin tones.
		public func name(_ emoji: Emoji, as written: String) -> String {
			let named = written.unicodeScalars.compactMap { scalar -> String? in
				guard scalar.value >= Texts.firstTone, scalar.value - Texts.firstTone < tones.count else { return nil }
				return tones[Int(scalar.value - Texts.firstTone)]
			}
			return ([emoji.name] + named).joined(separator: ", ")
		}
	}

	/// How long the count of an emoji takes to fade by half.
	private static let halfLife = 14.0 * 24 * 3600
	private static let (semicolon, bar, space, newLine) = (UInt8(ascii: ";"), UInt8(ascii: "|"), UInt8(ascii: " "), UInt8(ascii: "\n"))

	public let groups: [Group]
	private let words: Data
	/// Where the words of each emoji begin, and one more for the end.
	private let starts: [Int]
	/// The emojis kept, by their place in the list.
	private let shown: [Int: Emoji]

	/// - Parameters:
	///   - list: « emoji TAB name TAB skin tones » lines under « # group » ones; the first line names the versions.
	///   - words: For each emoji, in the same order, its names, « | », then the other words that find it.
	public init(list: String, words: Data) throws {
		var groups: [Group] = []
		var name = ""
		var emojis: [Emoji] = []
		var next = 0
		for line in list.split(separator: "\n").dropFirst() {
			if line.hasPrefix("# ") {
				if !emojis.isEmpty { groups.append(Group(name: name, emojis: emojis)) }
				name = String(line.dropFirst(2))
				emojis = []
				continue
			}
			let fields = line.split(separator: "\t")
			guard fields.count >= 2 else { throw KeyboardDataError("emojis: malformed line « \(line) »") }
			let tones = fields.count > 2 ? fields[2].split(separator: " ").map(String.init) : []
			emojis.append(Emoji(id: String(fields[0]), name: String(fields[1]), tones: tones, at: next))
			next += 1
		}
		if !emojis.isEmpty { groups.append(Group(name: name, emojis: emojis)) }
		var starts = [0]
		starts.reserveCapacity(next + 1)
		words.withUnsafeBytes { bytes in
			for (i, byte) in bytes.enumerated() where byte == Emojis.newLine { starts.append(i + 1) }
			if bytes.last != Emojis.newLine { starts.append(bytes.count + 1) }
		}
		guard starts.count == next + 1 else { throw KeyboardDataError("emojis: \(starts.count - 1) lines of words for \(next)") }
		self.init(groups: groups, words: words, starts: starts)
	}

	private init(groups: [Group], words: Data, starts: [Int]) {
		(self.groups, self.words, self.starts) = (groups, words, starts)
		shown = Dictionary(uniqueKeysWithValues: groups.flatMap(\.emojis).map { ($0.at, $0) })
	}

	/// The emojis that pass a test, each with the skin tones that pass it, without the groups it empties.
	public func keeping(_ passes: (String) -> Bool) -> Emojis {
		let kept = groups.compactMap { group -> Group? in
			let kept = group.emojis.filter { passes($0.id) }.map { emoji in
				// The tones of an emoji come with one version of the font: the first one speaks for the others.
				let hasTones = emoji.tones.first.map(passes) ?? false
				return hasTones || emoji.tones.isEmpty ? emoji : Emoji(id: emoji.id, name: emoji.name, tones: [], at: emoji.at)
			}
			return kept.isEmpty ? nil : Group(name: group.name, emojis: kept)
		}
		return Emojis(groups: kept, words: words, starts: starts)
	}

	// ======= Search =======

	/// How a word stands in the line of an emoji.
	private struct Match: OptionSet {
		let rawValue: Int

		/// A word begins so; one is just that; it is a whole name; it is one of the words beside the names.
		static let start = Match(rawValue: 1)
		static let whole = Match(rawValue: 2)
		static let name = Match(rawValue: 4)
		static let keyword = Match(rawValue: 8)
	}

	/// The words of a text without accents nor capitals, as those of the emojis are written.
	static func split(_ text: String) -> [String] {
		fold(text).unicodeScalars.split { !$0.isLetterOrDigit }.map { String(String.UnicodeScalarView($0)) }
	}

	/// A text as a search compares it: without capitals or accents.
	static func fold(_ text: String) -> String {
		text.lowercased().replacingOccurrences(of: "œ", with: "oe").replacingOccurrences(of: "æ", with: "ae")
			.replacingOccurrences(of: "ß", with: "ss").folding(options: .diacriticInsensitive, locale: nil)
	}

	/// The lines where a word begins like this one, and how it stands there.
	/// - Parameter names: The places of the names that count as names, or nil for all.
	private func lines(with word: String, names: Set<Int>? = nil) -> [Int: Match] {
		let asked = Array(word.utf8)
		var found: [Int: Match] = [:]
		words.withUnsafeBytes { bytes in
			// Both hold something: a list has its line of words, and a word its letters.
			let base = bytes.baseAddress!
			var from = 0
			while from < bytes.count, let hit = memmem(base + from, bytes.count - from, asked, asked.count) {
				let at = base.distance(to: UnsafeRawPointer(hit))
				let end = at + asked.count
				from = at + 1
				let before = at == 0 ? Emojis.newLine : bytes[at - 1]
				guard [Emojis.space, Emojis.semicolon, Emojis.bar, Emojis.newLine].contains(before) else { continue }
				let line = line(of: at)
				var match = Match.start
				let after = end < bytes.count ? bytes[end] : Emojis.newLine
				if [Emojis.space, Emojis.semicolon, Emojis.bar, Emojis.newLine].contains(after) {
					match.insert(.whole)
					let isKeyword = bytes[starts[line]..<at].contains(Emojis.bar)
					if isKeyword { match.insert(.keyword) } else if before != Emojis.space, after != Emojis.space {
						let place = bytes[starts[line]..<at].reduce(0) { $0 + ($1 == Emojis.semicolon ? 1 : 0) }
						if names?.contains(place) ?? true { match.insert(.name) }
					}
				}
				found[line, default: []].formUnion(match)
			}
		}
		return found
	}

	private func line(of at: Int) -> Int {
		var (low, high) = (0, starts.count - 1)
		while high - low > 1 {
			let middle = (low + high) / 2
			if starts[middle] <= at { low = middle } else { high = middle }
		}
		return low
	}

	/// How many words the shortest name with all these words has.
	private func length(_ line: Int, _ asked: [String], isWhole: Bool) -> Int {
		let text = String(decoding: words[words.startIndex + starts[line]..<words.startIndex + starts[line + 1] - 1], as: UTF8.self)
		let names = text.prefix { $0 != "|" }.split(separator: ";").map { $0.split(separator: " ") }
		return names.filter { name in
			asked.allSatisfy { word in name.contains { isWhole ? $0 == word : $0.hasPrefix(word) } }
		}.map(\.count).min() ?? .max
	}

	/// The emojis that have every word typed, or words that begin so. Whole words come first, then what is used the most,
	/// then the usual ones in their order, then those whose name says little else.
	public func search(_ text: String, uses: [String: Double] = [:], usual: [String] = []) -> [Emoji] {
		let asked = Emojis.split(text)
		guard let first = asked.first else { return [] }
		var found = lines(with: first)
		for word in asked.dropFirst() {
			let others = lines(with: word)
			found = found.reduce(into: [:]) { both, item in if let other = others[item.key] { both[item.key] = item.value.intersection(other) } }
		}
		let ranks = Dictionary(usual.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
		let ranked = found.compactMap { line, match -> (emoji: Emoji, key: [Double])? in
			guard let emoji = shown[line] else { return nil }
			let isWhole = match.contains(.whole)
			let key = [
				isWhole ? 0 : 1, -(uses[emoji.id] ?? -.greatestFiniteMagnitude), Double(ranks[emoji.id] ?? usual.count),
				Double(length(line, asked, isWhole: isWhole)), Double(line)
			]
			return (emoji, key)
		}
		return ranked.sorted { $0.key.lexicographicallyPrecedes($1.key) }.map(\.emoji)
	}

	/// Words of the search that stand in every sentence and would bring an emoji each time.
	private static let vague = Set(
		"""
		tres plus bien tout tous avec dans pour sans chez super comme fait bon bonne grand petit
		very with good well this that have from your what like nice more over open
		""".split(whereSeparator: \.isWhitespace).map(String.init))
	private static let shortestName = 3

	/// The emojis a word names by itself, the most used first; none for a word that says too little.
	/// - Parameter names: The places of the names that count, or nil for all; a word beside the names is of no language, and
	///   always does.
	public func named(_ word: String, uses: [String: Double], max: Int, names: Set<Int>? = nil) -> [String] {
		let word = Emojis.split(word).joined(separator: " ")
		guard word.count >= Emojis.shortestName, !Emojis.vague.contains(word) else { return [] }
		let isLong = word.count > Emojis.shortestName
		let found = lines(with: word, names: names).filter { $0.value.contains(.name) || (isLong && $0.value.contains(.keyword)) }.keys.sorted()
			.compactMap { shown[$0]?.id }
		let used = found.filter { uses[$0] != nil }.sorted { uses[$0]! > uses[$1]! }
		return Array((used + found.filter { uses[$0] == nil }).prefix(max))
	}

	// ======= Most used =======

	/// Counts a use. A count is kept as the time at which it would be worth one, so that it fades by itself.
	/// - Parameter now: In seconds since a fixed day.
	public static func use(_ emoji: String, in uses: inout [String: Double], now: Double) {
		let worth = uses[emoji].map { exp2(($0 - now) / halfLife) } ?? 0
		uses[emoji] = now + halfLife * log2(worth + 1)
	}

	/// The most used emojis, completed by the usual ones.
	public func mostUsed(_ uses: [String: Double], usual: [String], max: Int) -> [Emoji] {
		let byId = Dictionary(shown.values.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
		let used = uses.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
		var seen = Set<String>()
		return Array((used + usual).filter { seen.insert($0).inserted }.compactMap { byId[$0] }.prefix(max))
	}
}
