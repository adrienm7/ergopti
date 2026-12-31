// apps/ergoptia/src/ios/src/core/LayoutList.swift

import Foundation

/// A layout of the library, as the lists show it.
public struct LayoutItem: Identifiable, Hashable, Sendable {
	public let id: String
	public let name: String
	/// The code of the language it was made for.
	public let language: String
	public let source: String

	/// Whether it is a way of typing on big keys, rather than letters on the keys of any board.
	public var isBig: Bool { id.hasPrefix(LayoutItem.big) }
	private static let big = "board-"

	public init(id: String, name: String, language: String, source: String) {
		(self.id, self.name, self.language, self.source) = (id, name, language, source)
	}
}

/// What the site's analyzer measures on every layout, in French and in English: ten fingers on a computer keyboard.
public struct LayoutScores: Sendable {
	/// The columns of scores.tsv, in its order.
	public enum Measure: Int, CaseIterable, Sendable {
		case total, sameFinger, lateral, distance, alternation, rolls

		public var name: String {
			switch self {
			case .total: return "Performance"
			case .sameFinger: return "Doigts répétés"
			case .lateral: return "Écarts latéraux"
			case .distance: return "Distance"
			case .alternation: return "Alternance"
			case .rolls: return "Roulements"
			}
		}

		fileprivate var isBetterLow: Bool { self == .sameFinger || self == .lateral || self == .distance }

		fileprivate var unit: String {
			switch self {
			case .total: return ""
			case .distance: return "\u{202F}mm"
			case .sameFinger, .lateral, .alternation, .rolls: return "\u{202F}%"
			}
		}
	}

	/// The languages the layouts are measured in.
	static let languages = ["fr", "en"]
	/// The column of the characters a layout lacks, in percent, and the most a layout that writes a language lacks.
	private static let lacking = (column: Measure.allCases.count, most: 0.1)

	private let values: [String: [String: [Double]]]

	/// - Parameter tsv: For each layout and each language: its id, the language, then the measures.
	public init(tsv: String) throws {
		var values: [String: [String: [Double]]] = [:]
		for line in tsv.split(separator: "\n") {
			let fields = line.split(separator: "\t").map(String.init)
			let numbers = fields.dropFirst(2).compactMap(Double.init)
			guard numbers.count == LayoutScores.lacking.column + 1, fields.count == numbers.count + 2 else {
				throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "scores.tsv: « \(line) »"))
			}
			values[fields[0], default: [:]][fields[1]] = numbers
		}
		self.values = values
	}

	/// A measure in one language, or the mean of all without one; nil for a layout nobody measured.
	public func value(_ id: String, _ measure: Measure, in language: String?) -> Double? {
		let found = (language.map { [$0] } ?? LayoutScores.languages).compactMap { values[id]?[$0]?[measure.rawValue] }
		return found.isEmpty ? nil : found.reduce(0, +) / Double(found.count)
	}

	/// Whether a layout has the characters of a language.
	func writes(_ id: String, _ language: String) -> Bool {
		(values[id]?[language]?[LayoutScores.lacking.column]).map { $0 <= LayoutScores.lacking.most } ?? false
	}

	/// A measure as it stands beside a layout.
	public func figure(_ id: String, _ measure: Measure, in language: String?) -> String {
		guard let value = value(id, measure, in: language) else { return "non mesurée" }
		let decimals = measure == .total ? 0 : 1
		return value.formatted(.number.precision(.fractionLength(decimals)).locale(Locale(identifier: "fr_FR"))) + measure.unit
	}
}

/// The layouts of the library as the user asks for them: searched, filtered and sorted.
public struct LayoutList {
	public enum Filter: String, CaseIterable, Sendable {
		case all, french, english, both

		public var name: String {
			switch self {
			case .all: return "Toutes"
			case .french: return "Françaises"
			case .english: return "Anglaises"
			case .both: return "Les deux"
			}
		}

		/// What it keeps, in more words; nil when it keeps everything.
		public var help: String? {
			switch self {
			case .all: return nil
			case .french: return "Pensées pour le français"
			case .english: return "Pensées pour l’anglais"
			case .both: return "Écrivent tous les signes du français et de l’anglais"
			}
		}

		/// The language the measures are then those of.
		public var language: String? {
			switch self {
			case .french: return "fr"
			case .english: return "en"
			case .all, .both: return nil
			}
		}
	}

	public enum Order: Hashable, Sendable {
		case recent, name
		case measure(LayoutScores.Measure)

		public static let all: [Order] = [.recent, .name] + LayoutScores.Measure.allCases.map(Order.measure)

		public var title: String {
			switch self {
			case .recent: return "Récentes"
			case .name: return "Nom"
			case .measure(let measure): return measure.name
			}
		}

		/// Which end comes first.
		public var help: String {
			switch self {
			case .recent: return "La dernière utilisée d’abord"
			case .name: return "De A à Z"
			case .measure(.total): return "Note de l’ensemble : plus elle est haute, mieux c’est"
			case .measure(.sameFinger): return "Moins le même doigt tape deux fois de suite, mieux c’est"
			case .measure(.lateral): return "Moins l’index s’écarte de sa colonne, mieux c’est"
			case .measure(.distance): return "Moins les doigts font de chemin, mieux c’est"
			case .measure(.alternation): return "Plus les deux mains tapent à tour de rôle, mieux c’est"
			case .measure(.rolls): return "Plus les doigts d’une main s’enchaînent, mieux c’est"
			}
		}
	}

	/// Some layouts under one title.
	public struct Group: Identifiable {
		public enum Kind: Hashable {
			/// The results of a search or of a sort, which are one list without a title.
			case whole
			/// The one in use, then those used last.
			case recent
			case mine
			case language(String)
			/// The ways of typing that are not a layout of letters.
			case others
		}

		public let kind: Kind
		public let items: [LayoutItem]
		public var id: Kind { kind }

		/// Nothing for one list.
		public var title: String {
			switch kind {
			case .whole: return ""
			case .recent: return Texts.Layouts.recent
			case .mine: return Texts.OwnLayouts.mine
			case .language(let code): return LayoutList.name(ofLanguage: code)
			case .others: return Texts.Layouts.others
			}
		}
	}

	private let recent: [String]
	private let language: String?
	private let all: [LayoutItem]
	private let scores: LayoutScores

	/// - Parameters:
	///   - recent: The ids of the layouts used, the last one first.
	///   - language: That of the phone, whose layouts come before the others.
	public init(_ items: [LayoutItem], scores: LayoutScores, recent: [String], language: String?) {
		// A settings file may name one twice.
		let places = Dictionary(recent.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: min)
		func rank(_ item: LayoutItem) -> Int { places[item.id] ?? recent.count + (item.language == language ? 0 : 1) }
		all = items.sorted {
			let (a, b) = (rank($0), rank($1))
			return a != b ? a < b : LayoutList.isBefore($0.name, $1.name)
		}
		(self.scores, self.recent, self.language) = (scores, recent, language)
	}

	/// What found() gives, in groups with a title: the results of a search, and what a sort puts in order, stay one list.
	/// - Parameter current: The layout in use.
	public func groups(_ search: String, _ filter: Filter, _ order: Order, current: String) -> [Group] {
		let items = found(search, filter, order)
		guard order == .recent, search.trimmingCharacters(in: .whitespaces).isEmpty else {
			return items.isEmpty ? [] : [Group(kind: .whole, items: items)]
		}
		return LayoutList.groups(items, current: current, recent: recent, language: language) { LayoutList.name(ofLanguage: $0) }
	}

	/// The titled groups of some layouts, by the rules of Groups.java; both replay layout_groups_vectors.json.
	/// - Parameters:
	///   - items: In the order that each group keeps.
	///   - language: That of the phone, whose layouts come before the others.
	///   - name: How a language is called.
	static func groups(
		_ items: [LayoutItem], current: String, recent: [String], language: String?, name: (String) -> String
	) -> [Group] {
		var seen = Set<String>()
		let first = ([current] + recent).filter { seen.insert($0).inserted }.compactMap { id in items.first { $0.id == id } }
		let rest = Dictionary(grouping: items.filter { !seen.contains($0.id) }) { item -> Group.Kind in
			if item.id.hasPrefix(Backup.ownLayout) { return .mine }
			return item.isBig ? .others : .language(item.language)
		}
		let languages = Set(items.map(\.language)).sorted { a, b in
			a == language || (b != language && isBefore(name(a), name(b)))
		}
		let kinds = [.mine] + languages.map(Group.Kind.language) + [.others]
		let groups = [Group(kind: .recent, items: first)] + kinds.map { Group(kind: $0, items: rest[$0] ?? []) }
		return groups.filter { !$0.items.isEmpty }
	}

	private static func isBefore(_ a: String, _ b: String) -> Bool { a.localizedCaseInsensitiveCompare(b) == .orderedAscending }

	/// « Français » for « fr »; a code iOS does not know stays as it is.
	public static func name(ofLanguage code: String) -> String {
		let name = Locale.current.localizedString(forIdentifier: code) ?? code
		return name.prefix(1).localizedUppercase + name.dropFirst()
	}

	/// The layouts to show, those that nobody measured last.
	/// - Parameter search: A part of a name, of a source or of a language, whatever its capitals and accents.
	public func found(_ search: String, _ filter: Filter, _ order: Order) -> [LayoutItem] {
		let search = search.trimmingCharacters(in: .whitespaces)
		func has(_ text: String) -> Bool {
			search.isEmpty || text.range(of: search, options: [.caseInsensitive, .diacriticInsensitive]) != nil
		}
		let kept = all.filter { item in
			if let language = filter.language, item.language != language { return false }
			if filter == .both, !LayoutScores.languages.allSatisfy({ scores.writes(item.id, $0) }) { return false }
			return has("\(item.name) \(item.source) \(LayoutList.name(ofLanguage: item.language))")
		}
		// What is typed is a name first: a layout found by its source or its language comes after those it names.
		let sorted = sorted(kept, order, filter.language)
		return search.isEmpty ? sorted : sorted.filter { has($0.name) } + sorted.filter { !has($0.name) }
	}

	private func sorted(_ items: [LayoutItem], _ order: Order, _ language: String?) -> [LayoutItem] {
		switch order {
		case .recent: return items
		case .name: return items.sorted { LayoutList.isBefore($0.name, $1.name) }
		case .measure(let measure):
			let values = items.map { scores.value($0.id, measure, in: language) }
			// Equals keep the order of the last used, which no sort of Swift promises.
			let places = items.indices.sorted { a, b in
				guard let one = values[a], let two = values[b] else { return values[a] == nil && values[b] == nil ? a < b : values[a] != nil }
				return one == two ? a < b : (one < two) == measure.isBetterLow
			}
			return places.map { items[$0] }
		}
	}
}
