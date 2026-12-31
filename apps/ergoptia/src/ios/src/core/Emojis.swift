// apps/ergoptia/src/ios/src/core/Emojis.swift

import Foundation

/// Every emoji of Unicode, with its name, its skin tones and the words that find it, which come apart (EmojiNames.swift).
public struct Emojis: Sendable {
	public struct Emoji: Identifiable, Hashable, Sendable {
		public let id: String
		public let name: String
		/// The same emoji in each skin tone, none for most of them.
		public let tones: [String]
		/// Its place in the list, which the words that find it follow.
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

	public let groups: [Group]
	/// The words that find them; nil while their file has not come.
	private let names: EmojiNames?
	/// Whether they can be searched.
	public var hasNames: Bool { names != nil }
	/// The emojis kept, by their place in the list.
	private let shown: [Int: Emoji]

	/// - Parameters:
	///   - list: « emoji TAB name TAB skin tones » lines under « # group » ones; the first line names the versions.
	///   - names: The words that find them, made with this list (emoji-names.mjs); none before they came.
	public init(list: String, names: Data?) throws {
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
		self.init(groups: groups, names: try names.map { try EmojiNames($0, count: next) })
	}

	private init(groups: [Group], names: EmojiNames?) {
		(self.groups, self.names) = (groups, names)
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
		return Emojis(groups: kept, names: names)
	}

	// ======= Search =======

	/// The words of a text without accents nor capitals, as those of the emojis are written.
	static func split(_ text: String) -> [String] {
		fold(text).unicodeScalars.split { !$0.isLetterOrDigit }.map { String(String.UnicodeScalarView($0)) }
	}

	/// A text as a search compares it: without capitals or accents.
	static func fold(_ text: String) -> String {
		text.lowercased().replacingOccurrences(of: "œ", with: "oe").replacingOccurrences(of: "æ", with: "ae")
			.replacingOccurrences(of: "ß", with: "ss").folding(options: .diacriticInsensitive, locale: nil)
	}

	/// In which of its names each emoji has every one of these words, one bit for each name; without the emojis that lack one.
	private static func slots(_ names: EmojiNames, _ asked: [String], isWhole: Bool) -> [Int: UInt8] {
		// An emoji may have one word in a name and the other in another: no bit is then left, but it has them all.
		asked.dropFirst().reduce(names.found(asked[0], isWhole: isWhole)) { found, word in
			let other = names.found(word, isWhole: isWhole)
			return found.reduce(into: [:]) { both, item in if let slots = other[item.key] { both[item.key] = item.value & slots } }
		}
	}

	/// The emojis that have every word typed, or words that begin so. Whole words come first, then what is used the most,
	/// then the usual ones in their order, then those whose name says little else.
	public func search(_ text: String, uses: [String: Double] = [:], usual: [String] = []) -> [Emoji] {
		let asked = Emojis.split(text)
		guard let names, !asked.isEmpty else { return [] }
		let wholes = Emojis.slots(names, asked, isWhole: true)
		let found = Emojis.slots(names, asked, isWhole: false)
		let ranks = Dictionary(usual.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
		let ranked = found.compactMap { at, slots -> (emoji: Emoji, key: [Double])? in
			guard let emoji = shown[at] else { return nil }
			let whole = wholes[at]
			let key = [
				whole == nil ? 1 : 0, -(uses[emoji.id] ?? -.greatestFiniteMagnitude), Double(ranks[emoji.id] ?? usual.count),
				Double(names.length(at, whole ?? slots)), Double(at)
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
	public func named(_ word: String, uses: [String: Double], max: Int) -> [String] {
		let asked = Emojis.split(word)
		let word = asked.joined(separator: " ")
		guard let names, word.count >= Emojis.shortestName, !Emojis.vague.contains(word) else { return [] }
		let isLong = word.count > Emojis.shortestName
		let found = Emojis.slots(names, asked, isWhole: true).filter { at, slots in
			names.length(at, slots) == asked.count || (isLong && slots & EmojiNames.keywords != 0)
		}.keys.sorted().compactMap { shown[$0]?.id }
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
