// apps/ergoptia/src/ios/src/core/EmojiShelf.swift

import Foundation

/// The page of the emojis without its views: what it lists, the group it stands on, and the skin tone of each emoji.
public struct EmojiShelf {
	/// Emojis under one title, « » for none.
	public struct Section {
		public let title: String
		public let emojis: [Emojis.Emoji]
	}

	/// The sign of each group, in the order of Unicode, after that of the most used ones.
	private static let symbols = [  // system-api: the names Apple gives its signs
		"clock", "face.smiling", "person", "leaf", "cup.and.saucer", "car", "soccerball", "lightbulb", "heart", "flag"
	]

	private let emojis: Emojis
	private let texts: Emojis.Texts
	private let uses: [String: Double]
	/// The skin tone last chosen for each emoji.
	private var tones: [String: String]
	public private(set) var sections: [Section] = []
	/// What to say in place of an empty list, or nil.
	public private(set) var notice: String?
	/// The group whose tab is lit.
	public private(set) var current = 0

	public init(emojis: Emojis, texts: Emojis.Texts, uses: [String: Double], tones: [String: String]) {
		(self.emojis, self.texts, self.uses, self.tones) = (emojis, texts, uses, tones)
	}

	// ======= List =======

	/// Lists what is asked.
	/// - Parameters:
	///   - asked: What is searched, or nil while nothing is.
	///   - most: How many of the most used ones there is room for.
	public mutating func fill(_ asked: String?, most: Int) {
		notice = nil
		guard let asked else {
			sections = [Section(title: Texts.Emojis.mostUsed, emojis: used(most))]
				+ emojis.groups.map { Section(title: texts.titles[$0.name] ?? $0.name, emojis: $0.emojis) }
			return
		}
		let isAsked = asked.contains { !$0.isWhitespace }
		let found = isAsked ? emojis.search(asked, uses: uses, usual: texts.usual) : used(most)
		sections = [Section(title: "", emojis: found)]
		if found.isEmpty { notice = Texts.Emojis.nothing.with("text", asked) }
	}

	private func used(_ most: Int) -> [Emojis.Emoji] { emojis.mostUsed(uses, usual: texts.usual, max: most) }

	/// The first emoji found, which Enter writes.
	public var first: Emojis.Emoji? { sections.first?.emojis.first }

	// ======= Groups =======

	/// The tab of each group.
	public var tabs: [(symbol: String, title: String)] { zip(EmojiShelf.symbols, sections).map { ($0, $1.title) } }

	/// Whether a group can be gone to.
	public func has(group: Int) -> Bool { sections.indices.contains(group) && !sections[group].emojis.isEmpty }

	/// The list stands on another group.
	/// - Returns: Whether its tab was not lit yet.
	public mutating func stand(on group: Int) -> Bool {
		defer { current = group }
		return group != current
	}

	// ======= Skin tones =======

	/// An emoji with the skin tone last chosen for it.
	public func written(_ emoji: Emojis.Emoji) -> String { tones[emoji.id] ?? emoji.id }

	public func name(_ emoji: Emojis.Emoji) -> String { name(emoji, as: written(emoji)) }

	public func name(_ emoji: Emojis.Emoji, as written: String) -> String { texts.name(emoji, as: written) }

	/// Every way to write an emoji, the one without a tone first; none when it has no tone.
	public func choices(_ emoji: Emojis.Emoji) -> [String] { emoji.tones.isEmpty ? [] : [emoji.id] + emoji.tones }

	public mutating func choose(_ written: String, for emoji: Emojis.Emoji) { tones[emoji.id] = written == emoji.id ? nil : written }
}
