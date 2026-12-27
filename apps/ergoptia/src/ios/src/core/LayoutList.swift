// apps/ergoptia/src/ios/src/core/LayoutList.swift

import Foundation

/// The list of layouts, over the keys and in the app: what it keeps, in which order, and what it says of each.
public struct LayoutList: Sendable {
	/// A layout of the library, as a list shows it.
	public struct Item: Identifiable, Hashable, Sendable {
		public let id: String
		public let name: String
		/// The code of its language, and its name in French.
		public let language: String
		public let languageName: String
		public let source: String
	}

	/// A line of a menu: a name, and what it means.
	public struct Choice: Hashable, Sendable {
		public let name: String
		public let help: String
	}

	/// The texts and the measures both phones share (layouts.json).
	private struct Texts: Decodable, Sendable {
		struct Filter: Decodable, Sendable {
			let name, help, language, writes: String
		}

		struct Order: Decodable, Sendable {
			let name, help: String
		}

		struct Measure: Decodable, Sendable {
			let name, help, unit: String
			let less: Bool
		}

		let recent: String
		let filters: [Filter]
		let orders: [Order]
		let measures: [Measure]
	}

	/// The languages the analysis measures; a layout made for neither is judged on both.
	private static let measured = ["fr", "en"]
	/// The column that tells what share of a language a layout cannot write, and the most of it that still counts as writing it.
	private static let unsupported = 6
	private static let lacking = 0.1
	/// The first orders: the last used, then the name.
	private static let byName = 1
	private static let mostRecent = 10

	private let texts: Texts
	private let items: [Item]
	/// What the analysis found for « id language ».
	private let scores: [String: [Double]]

	/// - Parameters:
	///   - texts: layouts.json of the shared data.
	///   - index: Id, name, language and source of each layout.
	///   - scores: scores.tsv: id, language, then one column for each measure.
	///   - imported: The files of the layouts the user imported, by id: they count as French ones, as on Android.
	public init(texts: Data, index: Data, scores: String, imported: [String: Data] = [:]) throws {
		self.texts = try JSONDecoder().decode(Texts.self, from: texts)
		let french = Locale(identifier: "fr_FR")
		let own = try imported.sorted { $0.key < $1.key }.map { [$0.key, try Layout(id: $0.key, json: $0.value).name, LayoutList.measured[0], "Importée"] }
		items = try (JSONDecoder().decode([[String]].self, from: index) + own).map { fields in
			guard fields.count == 4 else { throw KeyboardDataError("layouts: malformed line \(fields)") }
			return Item(
				id: fields[0], name: fields[1], language: fields[2],
				languageName: french.localizedString(forLanguageCode: fields[2]) ?? fields[2], source: fields[3])
		}
		let least = LayoutList.unsupported + 1
		self.scores = Dictionary(
			uniqueKeysWithValues: try scores.split(separator: "\n").map { line in
				let fields = line.split(separator: "\t")
				let values = fields.dropFirst(2).compactMap { Double($0) }
				guard fields.count > 2, values.count >= least else { throw KeyboardDataError("scores: malformed line « \(line) »") }
				return ("\(fields[0]) \(fields[1])", values)
			})
	}

	public var filters: [Choice] { texts.filters.map { Choice(name: $0.name, help: $0.help) } }
	/// The orders, those of the analysis last.
	public var orders: [Choice] {
		texts.orders.map { Choice(name: $0.name, help: $0.help) } + texts.measures.map { Choice(name: $0.name, help: $0.help) }
	}
	/// Where the orders of the analysis begin.
	public var firstMeasure: Int { texts.orders.count }

	public var count: Int { items.count }
	public func has(_ id: String) -> Bool { items.contains { $0.id == id } }
	public func name(of id: String) -> String { items.first { $0.id == id }?.name ?? id }

	/// A measure in one language, or the mean of both; nil for a layout nobody measured.
	private func value(_ id: String, _ language: String, _ column: Int) -> Double? {
		if !language.isEmpty { return scores["\(id) \(language)"]?[column] }
		let both = LayoutList.measured.compactMap { scores["\(id) \($0)"]?[column] }
		return both.count == LayoutList.measured.count ? both.reduce(0, +) / Double(both.count) : nil
	}

	private func writes(_ id: String, _ language: String) -> Bool {
		value(id, language, LayoutList.unsupported).map { $0 <= LayoutList.lacking } ?? false
	}

	/// The layouts found, in the order asked.
	/// - Parameters:
	///   - text: What is searched: a name first, then a source or a language.
	///   - filter: The place of a filter in `filters`.
	///   - order: The place of an order in `orders`.
	///   - recent: The layouts used last, the last one first; empty until the user chooses.
	public func found(_ text: String = "", filter: Int = 0, order: Int = 0, recent: [String] = []) -> [Item] {
		let filter = texts.filters[min(max(filter, 0), texts.filters.count - 1)]
		let asked = LayoutList.folded(text).trimmingCharacters(in: .whitespaces)
		let written = filter.writes.split(separator: ",").map(String.init)
		let kept = items.filter { item in
			(filter.language.isEmpty || item.language == filter.language) && written.allSatisfy { writes(item.id, $0) }
				&& (asked.isEmpty || LayoutList.folded("\(item.name) \(item.source) \(item.languageName)").contains(asked))
		}
		let last = recent.isEmpty ? texts.recent.split(separator: ",").map(String.init) : recent
		// Every order begins with whether what was typed is in the name, and ends with the name.
		let keyed = kept.map { item in
			(item: item, isNamed: asked.isEmpty || LayoutList.folded(item.name).contains(asked), rank: rank(item, order, filter.language, last))
		}
		return keyed.sorted { a, b in
			if a.isNamed != b.isNamed { return a.isNamed }
			if a.rank != b.rank { return a.rank < b.rank }
			let names = (LayoutList.folded(a.item.name), LayoutList.folded(b.item.name))
			return names.0 != names.1 ? names.0 < names.1 : a.item.id < b.item.id
		}.map(\.item)
	}

	/// The place of a layout in an order: the smaller, the earlier.
	private func rank(_ item: Item, _ order: Int, _ language: String, _ last: [String]) -> Double {
		if order == LayoutList.byName { return 0 }
		if order >= firstMeasure, order - firstMeasure < texts.measures.count {
			let column = order - firstMeasure
			guard let value = value(item.id, language, column) else { return .infinity }
			return texts.measures[column].less ? value : -value
		}
		if let place = last.firstIndex(of: item.id) { return Double(place) }
		return Double(last.count + (item.language == LayoutList.measured[0] ? 0 : 1))
	}

	/// What sorts the list, as it is shown beside a layout; nil for the orders that need no figure.
	public func figure(_ item: Item, filter: Int, order: Int) -> String? {
		let column = order - firstMeasure
		guard column >= 0, column < texts.measures.count else { return nil }
		let language = texts.filters[min(max(filter, 0), texts.filters.count - 1)].language
		guard let value = value(item.id, language, column) else { return "non mesurée" }
		// The overall score is a mark: its decimals would tell nothing.
		return String(format: column == 0 ? "%.0f" : "%.1f", value).replacingOccurrences(of: ".", with: ",") + texts.measures[column].unit
	}

	/// The layouts used last once this one is chosen.
	public func recent(_ recent: [String], after id: String) -> [String] {
		let last = recent.isEmpty ? texts.recent.split(separator: ",").map(String.init) : recent
		return Array(([id] + last.filter { $0 != id }).prefix(LayoutList.mostRecent))
	}

	private static func folded(_ text: String) -> String {
		text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
	}
}
