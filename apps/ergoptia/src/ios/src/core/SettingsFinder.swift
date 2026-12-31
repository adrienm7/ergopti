// apps/ergoptia/src/ios/src/core/SettingsFinder.swift

import ErgoptiSearch
import Foundation

/// Every line of the settings, found by what someone calls it, as on Android. The lines come from the catalog, so a new
/// setting is found without a list to keep; those another setting hides are found too, and lead to that one. The search
/// itself is the shared engine; what people call each setting is a file of the shared data.
public struct SettingsFinder: Sendable {
	public struct Line: Identifiable, Sendable {
		public let id: String
		/// The page it stands on, by its id.
		public let page: String
		public let title: String
		public let name: String
		public let help: String
		/// What else finds it: the names of its choices.
		let words: [String]
		/// What hides it as the settings are, or nil.
		let condition: SettingsCatalog.Condition?

		public init(
			id: String, page: String, title: String, name: String, help: String = "", words: [String] = [],
			condition: SettingsCatalog.Condition? = nil
		) {
			(self.id, self.page, self.title, self.name, self.help, self.words, self.condition) = (id, page, title, name, help, words, condition)
		}
	}

	/// One answer: a line, whether the search is sure of it, and the parts of its name to mark, in UTF-16 units.
	public struct Found: Identifiable, Sendable {
		public let line: Line
		public let isSure: Bool
		public let marks: [Range<Int>]
		public var id: String { line.id }
	}

	/// The search, ready to answer each letter typed.
	public struct Ready: Sendable {
		fileprivate let lines: [Line]
		fileprivate let index: SearchIndex

		/// The lines that answer, the best first: those the search is sure of, then a few it is not.
		public func find(_ asked: String) -> [Found] {
			let found = index.search(asked, limit: most).compactMap { result in
				Int(result.id).map {
					Found(line: lines[$0], isSure: result.isSure, marks: result.language == SettingsFinder.askedIn[0] ? result.inTitle : [])
				}
			}
			return found.filter(\.isSure) + found.filter { !$0.isSure }.prefix(maybes)
		}
	}

	public static let most = Tuning.Finder.most
	private static let maybes = Tuning.Finder.maybes
	/// The languages people may ask in: that of the pages first.
	private static let askedIn = ["fr", "en"]

	private let lines: [Line]
	/// The rows that change the settings of the hidden pages, by the ids of these.
	private let setters: [String: String]

	/// - Parameter others: The lines that no page of the catalog holds.
	public init(_ catalog: SettingsCatalog, others: [Line] = []) {
		lines = catalog.pages.filter { $0.isHidden != true }.flatMap { page in
			page.rows.map {
				Line(
					id: $0.id, page: page.id, title: page.title, name: $0.label, help: $0.help ?? "",
					words: ($0.names ?? []) + ($0.alsoNames ?? []), condition: $0.when)
			}
		} + others
		setters = Dictionary(uniqueKeysWithValues: catalog.pages.flatMap(\.rows).compactMap { row in row.setBy.map { (row.id, $0) } })
	}

	/// Gets ready to search; long enough on an old phone to stay off the main thread.
	/// - Parameters:
	///   - called: What people call the settings, one to a line: its label in each language, then its names in each.
	///   - near: The letters around each letter of the layout in use.
	public func ready(called: String, near: [Character: String] = [:]) -> Ready {
		let rows = called.split(separator: "\n").map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
		let known = Dictionary(grouping: rows) { $0[0] }
		let entries = lines.enumerated().flatMap { at, line -> [SearchEntry] in
			let same = known[line.name] ?? []
			return SettingsFinder.askedIn.enumerated().compactMap { column, language in
				let names = same.flatMap { $0[SettingsFinder.askedIn.count + column].split(separator: "|").map(String.init) }
				if column == 0 {
					return SearchEntry(
						id: String(at), language: language, title: line.name, description: line.help, section: line.title, synonyms: names,
						keywords: line.words)
				}
				// A line no file names has only the words of its page.
				return same.first.map { SearchEntry(id: String(at), language: language, title: $0[column], synonyms: names) }
			}
		}
		return Ready(lines: lines, index: SearchIndex(entries, near: near))
	}

	/// The setting that hides a line for now, or nil for one in sight.
	public func behind(_ line: Line, _ settings: Settings) -> Line? {
		guard let condition = line.condition, !settings.holds(condition) else { return nil }
		let cause = setters[condition.id] ?? condition.id
		return lines.first { $0.id == cause }.map { behind($0, settings) ?? $0 }
	}

	/// Words without accents nor signs, one space between two.
	static func plain(_ text: String) -> String {
		text.lowercased().replacingOccurrences(of: "œ", with: "oe").replacingOccurrences(of: "æ", with: "ae")
			.folding(options: .diacriticInsensitive, locale: nil)
			.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
	}
}

extension Layout {
	/// The keys that write letters, as a keyboard of the United States prints them: the layouts name them so.
	private static let keys = [
		["KeyQ", "KeyW", "KeyE", "KeyR", "KeyT", "KeyY", "KeyU", "KeyI", "KeyO", "KeyP"],
		["KeyA", "KeyS", "KeyD", "KeyF", "KeyG", "KeyH", "KeyJ", "KeyK", "KeyL", "Semicolon"],
		["KeyZ", "KeyX", "KeyC", "KeyV", "KeyB", "KeyN", "KeyM", "Comma", "Period", "Slash"]
	]
	/// The keys around one, as rows below it then keys to its right: each row stands a little to the right of the one above.
	private static let around = [(0, -1), (0, 1), (-1, 0), (-1, 1), (1, -1), (1, 0)]

	/// The letters around each letter; none for a board of big keys, where a finger misses otherwise.
	public var near: [Character: String] {
		if big != nil { return [:] }
		func letter(_ row: Int, _ at: Int) -> Character? {
			guard Layout.keys.indices.contains(row), Layout.keys[row].indices.contains(at), isWanted(Layout.keys[row][at]),
				let text = value(Layout.keys[row][at], []), text.count == 1
			else { return nil }
			return text.first
		}
		var near: [Character: String] = [:]
		for (row, keys) in Layout.keys.enumerated() {
			for at in keys.indices {
				if let own = letter(row, at) { near[own] = String(Layout.around.compactMap { letter(row + $0.0, at + $0.1) }) }
			}
		}
		return near
	}
}

extension SettingsCatalog {
	/// A row by its id, whatever its page.
	public func row(_ id: String) -> Row? { pages.lazy.flatMap(\.rows).first { $0.id == id } }
}
