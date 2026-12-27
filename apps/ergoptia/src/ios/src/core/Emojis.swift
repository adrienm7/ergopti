// apps/ergoptia/src/ios/src/core/Emojis.swift

import Foundation

/// Every emoji of Unicode, with its name and the words that find it.
public struct Emojis: Sendable {
	public struct Emoji: Identifiable, Hashable, Sendable {
		public let id: String
		public let name: String
		let words: String
	}

	public struct Group: Sendable {
		public let name: String
		public let emojis: [Emoji]
	}

	/// How long the count of an emoji takes to fade by half.
	private static let halfLife = 14.0 * 24 * 3600

	public let groups: [Group]

	/// - Parameters:
	///   - list: « emoji TAB name » lines under « # group » ones; the first line names the versions.
	///   - words: For each emoji, in the same order, what finds it.
	public init(list: String, words: String) throws {
		let lines = list.split(separator: "\n").dropFirst()
		let words = words.split(separator: "\n", omittingEmptySubsequences: false)
		var groups: [Group] = []
		var name = ""
		var emojis: [Emoji] = []
		var next = 0
		for line in lines {
			if line.hasPrefix("# ") {
				if !emojis.isEmpty { groups.append(Group(name: name, emojis: emojis)) }
				name = String(line.dropFirst(2))
				emojis = []
				continue
			}
			let fields = line.split(separator: "\t")
			guard fields.count >= 2, next < words.count else { throw KeyboardDataError("emojis: malformed line « \(line) »") }
			emojis.append(Emoji(id: String(fields[0]), name: String(fields[1]), words: String(words[next])))
			next += 1
		}
		if !emojis.isEmpty { groups.append(Group(name: name, emojis: emojis)) }
		self.groups = groups
	}

	private init(groups: [Group]) { self.groups = groups }

	/// The emojis that pass a test, without the groups it empties.
	public func keeping(_ passes: (String) -> Bool) -> Emojis {
		Emojis(groups: groups.compactMap { group in
			let kept = group.emojis.filter { passes($0.id) }
			return kept.isEmpty ? nil : Group(name: group.name, emojis: kept)
		})
	}

	/// The emojis whose words begin with each of those typed.
	public func search(_ text: String) -> [Emoji] {
		let asked = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).split(separator: " ")
		if asked.isEmpty { return [] }
		return groups.flatMap(\.emojis).filter { emoji in
			let words = emoji.words.split { " ;|".contains($0) }
			return asked.allSatisfy { start in words.contains { $0.hasPrefix(start) } }
		}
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
		let word = word.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
		guard word.count >= Emojis.shortestName, !Emojis.vague.contains(word) else { return [] }
		let found = groups.flatMap(\.emojis).filter { emoji in
			let parts = emoji.words.split(separator: "|", maxSplits: 1)
			if parts.first?.split(separator: ";").contains(where: { $0 == word }) ?? false { return true }
			return word.count > Emojis.shortestName && parts.count > 1 && parts[1].split(separator: " ").contains { $0 == word }
		}.map(\.id)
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

	public static func mostUsed(_ uses: [String: Double], max: Int) -> [String] {
		uses.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(max).map(\.key)
	}
}
