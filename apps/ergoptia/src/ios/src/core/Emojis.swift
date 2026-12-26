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

	/// The emojis whose words begin with each of those typed.
	public func search(_ text: String) -> [Emoji] {
		let asked = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).split(separator: " ")
		if asked.isEmpty { return [] }
		return groups.flatMap(\.emojis).filter { emoji in
			let words = emoji.words.split { " ;|".contains($0) }
			return asked.allSatisfy { start in words.contains { $0.hasPrefix(start) } }
		}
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
