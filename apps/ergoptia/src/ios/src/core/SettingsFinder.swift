// apps/ergoptia/src/ios/src/core/SettingsFinder.swift

import Foundation

/// Every line of the settings, found by a few words, as on Android. The lines come from the catalog, so a new setting is
/// found without a list to keep; those another setting hides are found too, and lead to that one.
public struct SettingsFinder: Sendable {
	public struct Line: Identifiable, Sendable {
		public let id: String
		/// The page it stands on, by its id.
		public let page: String
		public let title: String
		public let name: String
		public let help: String
		/// The section it stands in, or an empty text for a page itself.
		public let section: String
		/// Why iOS lacks it, or nil.
		public let reason: String?
		/// Where it is, for who reads the results.
		public var place: String { section.isEmpty || section == name ? (name == title ? help : title) : "\(title) › \(section)" }
		/// What hides it as the settings are, or nil.
		let condition: SettingsCatalog.Condition?
		fileprivate let asName, asRest: String

		/// - Parameter words: What else finds it: the names of its choices.
		public init(id: String, page: String, title: String, name: String, help: String = "", words: [String] = []) {
			self.init(id: id, page: page, title: title, name: name, help: help, section: "", words: words, condition: nil, reason: nil)
		}

		fileprivate init(
			id: String, page: String, title: String, name: String, help: String, section: String, words: [String],
			condition: SettingsCatalog.Condition?, reason: String?
		) {
			(self.id, self.page, self.title, self.name, self.help) = (id, page, title, name, help)
			(self.section, self.condition, self.reason) = (section, condition, reason)
			asName = " " + SettingsFinder.plain(name)
			asRest = " " + SettingsFinder.plain(([help, section, title] + words).joined(separator: " "))
		}
	}

	/// How well a word answers, from the beginning of a name to the inside of its help.
	private enum Mark {
		static let begins = Tuning.Finder.begins
		static let inName = Tuning.Finder.inName
		static let insideName = Tuning.Finder.insideName
		static let beginsAlmost = Tuning.Finder.beginsAlmost
		static let inRest = Tuning.Finder.inRest
		static let insideRest = Tuning.Finder.insideRest
	}

	/// The least letters of a word that may hold one mistake.
	private static let forgiven = Tuning.Finder.forgiven
	/// The most letters of a word whose last « s » or « x » is its own.
	private static let singular = Tuning.Finder.singular
	public static let most = Tuning.Finder.most

	private let lines: [Line]
	/// The rows that change the settings of the hidden pages, by the ids of these.
	private let setters: [String: String]

	/// - Parameter others: The lines that no page of the catalog holds.
	public init(_ catalog: SettingsCatalog, others: [Line] = []) {
		lines = catalog.pages.filter { $0.isHidden != true }.flatMap { page in
			[
				Line(
					id: page.id, page: page.id, title: page.title, name: page.title, help: page.help ?? "", section: "",
					words: [page.words ?? ""], condition: nil, reason: page.reason)
			] + page.sections.flatMap { section in
				// The setting itself is found, not the lines that lead to it.
				section.rows.filter { $0.type != .link }.map {
					Line(
						id: $0.id, page: page.id, title: page.title, name: $0.label, help: $0.help ?? "", section: section.title,
						words: ($0.names ?? []) + ($0.alsoNames ?? []) + [section.words ?? ""], condition: $0.when, reason: $0.reason)
				}
			}
		} + others
		setters = Dictionary(uniqueKeysWithValues: catalog.pages.flatMap(\.rows).compactMap { row in row.setBy.map { (row.id, $0) } })
	}

	/// The setting that hides a line for now, or nil for one in sight.
	public func behind(_ line: Line, _ settings: Settings) -> Line? {
		guard let condition = line.condition.flatMap(settings.failing) else { return nil }
		let cause = setters[condition.id] ?? condition.id
		return lines.first { $0.id == cause }.map { behind($0, settings) ?? $0 }
	}

	/// Words without accents nor signs, one space between two.
	static func plain(_ text: String) -> String {
		text.lowercased().replacingOccurrences(of: "œ", with: "oe").replacingOccurrences(of: "æ", with: "ae")
			.folding(options: .diacriticInsensitive, locale: nil)
			.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
	}

	/// The lines that hold every word asked, the best first; one mistake a word is forgiven when nothing holds them.
	public func find(_ asked: String) -> [Line] {
		let words = SettingsFinder.plain(asked).split(separator: " ").map { word in
			// A plural finds its singular.
			word.count > SettingsFinder.singular && (word.hasSuffix("s") || word.hasSuffix("x")) ? String(word.dropLast()) : String(word)
		}
		if words.isEmpty { return [] }
		for forgives in [false, true] {
			let found = lines.enumerated().compactMap { at, line in SettingsFinder.mark(line, words, forgives).map { (at, line, $0) } }
			if found.isEmpty { continue }
			let best = found.sorted { (-$0.2, $0.0) < (-$1.2, $1.0) }.prefix(SettingsFinder.most).map(\.1)
			// Among the best, what iOS lacks comes after what can be changed.
			return best.filter { $0.reason == nil } + best.filter { $0.reason != nil }
		}
		return []
	}

	/// The lines that answer best to a part of what was asked, for when nothing holds every word of it.
	public func maybe(_ asked: String) -> [Line] {
		let words = SettingsFinder.plain(asked).split(separator: " ").filter { $0.count >= Tuning.Finder.shortestPart }
		var found: [Line] = []
		for length in stride(from: Tuning.Finder.longestPart, through: Tuning.Finder.shortestPart, by: -1) {
			for word in words {
				for line in find(String(word.prefix(length))) where !found.contains(where: { ($0.id, $0.page) == (line.id, line.page) }) {
					found.append(line)
					if found.count == Tuning.Finder.maybe { return found }
				}
			}
		}
		return found
	}

	/// How well a line answers, nil when a word is missing.
	private static func mark(_ line: Line, _ words: [String], _ forgives: Bool) -> Int? {
		var all = 0
		for word in words {
			let mayErr = forgives && word.count >= forgiven
			let marks = [
				(Mark.begins, line.asName.hasPrefix(" " + word)), (Mark.inName, line.asName.contains(" " + word)),
				(Mark.insideName, line.asName.contains(word)), (Mark.inRest, line.asRest.contains(" " + word)),
				(Mark.insideRest, line.asRest.contains(word)), (Mark.beginsAlmost, mayErr && begins(Array(line.asName.dropFirst()), Array(word))),
				(Mark.inRest, mayErr && isNear(line.asName, word)),
				(Mark.insideRest, mayErr && isNear(line.asRest, word))
			]
			guard let mark = marks.first(where: \.1)?.0 else { return nil }
			all += mark
		}
		return all
	}

	/// Whether a word of a text begins like this one, but for one letter.
	private static func isNear(_ text: String, _ word: String) -> Bool {
		let word = Array(word)
		return text.split(separator: " ").contains { $0.count >= word.count - 1 && begins(Array($0), word) }
	}

	/// One letter changed, missing, added, or two that changed places.
	private static func begins(_ text: [Character], _ word: [Character]) -> Bool {
		let same = zip(text, word).prefix { $0 == $1 }.count
		if same == word.count { return true }
		func goesOn(_ from: Int, _ wordFrom: Int) -> Bool { from <= text.count && text[from...].starts(with: word[wordFrom...]) }
		if goesOn(same, same + 1) || goesOn(same + 1, same + 1) || goesOn(same + 1, same) { return true }
		return same + 1 < word.count && same + 1 < text.count && word[same] == text[same + 1] && word[same + 1] == text[same]
			&& goesOn(same + 2, same + 2)
	}
}

extension SettingsCatalog {
	/// A row by its id, whatever its page.
	public func row(_ id: String) -> Row? { pages.lazy.flatMap(\.rows).first { $0.id == id } }
}
