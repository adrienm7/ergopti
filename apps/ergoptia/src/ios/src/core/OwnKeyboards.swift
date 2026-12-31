// apps/ergoptia/src/ios/src/core/OwnKeyboards.swift

import Foundation

/// The keyboards of the user, in their order: each is a layout with the languages typed on it. The same layout may be
/// there twice. The rules, and the cases that hold both phones to them, are those of the touch-keyboard package
/// (keyboards.json, keyboards_vectors.json).
public struct OwnKeyboards: Equatable, Sendable {
	/// What keyboards.json holds.
	public struct Rules: Decodable, Sendable {
		/// How a language is written.
		public enum Input: String, Decodable, Sendable {
			/// What the keys write is the text.
			case letters
			/// The keys spell, and the text is chosen among candidates.
			case conversion
		}

		public struct Language: Decodable, Sendable {
			public let id: String
			public let input: Input
			/// The letters with an accent it writes, the most frequent first.
			public let accents: String
		}

		public let most: Int
		public let rise, row: Double
		/// How far a finger slides along the space bar to change of keyboard, where that moves no cursor, in points.
		public let slide: Double
		public let shownMs: Int
		public let byApp: String
		/// What the identity of a keyboard and the code of a language look like.
		public let id, code: String
		public let languages: [Language]

		private enum CodingKeys: String, CodingKey {
			case most, rise, row, id, code, languages
			case slide = "slide_dp"
			case shownMs = "shown_ms"
			case byApp = "by_app"
		}
	}

	/// One of them.
	public struct Keyboard: Codable, Equatable, Identifiable, Sendable {
		public let id: String
		public var layout: String
		/// The languages typed on it, the main one first: it is the one dictated and read aloud.
		public var languages: [String]
		/// The name the user gave, or nil.
		public var name: String?

		init(id: String, layout: String, languages: [String], name: String? = nil) {
			(self.id, self.layout, self.languages, self.name) = (id, layout, languages, name)
		}

		/// What the space bar says: « AZERTY · FR DE ».
		public func title(layout: String) -> String {
			([name ?? layout] + (languages.isEmpty ? [] : [languages.map { $0.uppercased() }.joined(separator: " ")])).joined(separator: " · ")
		}

		/// What a screen reader says: « AZERTY, Français, Allemand ».
		public func said(layout: String, languages names: [String]) -> String { ([name ?? layout] + names).joined(separator: ", ") }

		/// Whether what is of one language, or of none, is of use there.
		public func serves(_ language: String) -> Bool { language.isEmpty || languages.contains(language) }

		/// A letter with its accents, those of its languages first and the others in the order everyone has.
		/// - Parameter usual: The letter, then its accents.
		public func accents(_ usual: String, _ known: [Rules.Language]) -> String {
			let own = languages.flatMap { id in known.filter { $0.id == id }.flatMap(\.accents) }.filter(usual.dropFirst().contains)
			return (Array(usual.prefix(1)) + own + Array(usual.dropFirst())).reduce(into: "") { if !$0.contains($1) { $0.append($1) } }
		}

		/// The ways to write it needs: « letters » for all the languages written so, then each language that converts. More than
		/// one means a key that goes from one to the other.
		public func inputs(_ known: [Rules.Language]) -> [String] {
			let converted = languages.filter { id in known.contains { $0.id == id && $0.input == .conversion } }
			let isLetters = converted.isEmpty || languages.contains { id in known.contains { $0.id == id && $0.input == .letters } }
			return (isLetters ? [Rules.Input.letters.rawValue] : []) + converted
		}
	}

	/// The keyboards shown above a held space bar, the nearest to the finger first.
	public struct Above: Equatable, Sendable {
		public let shown: [Keyboard]
		/// Whether one more row leads to the whole list.
		public let hasAll: Bool
	}

	public private(set) var all: [Keyboard]

	private static let mark = "k"

	/// The one keyboard of who never made a list, from the settings that held it.
	public init(layout: String, languages: [String]) { all = [Keyboard(id: "\(OwnKeyboards.mark)1", layout: layout, languages: languages)] }

	/// - Parameter text: What `text` gave.
	/// - Throws: On anything it would not have given.
	public init(text: String, _ rules: Rules) throws {
		let all = try JSONDecoder().decode([Keyboard].self, from: Data(text.utf8))
		let (id, code) = (try Regex(rules.id), try Regex(rules.code))
		let isSound = (1...rules.most).contains(all.count) && Set(all.map(\.id)).count == all.count && all.allSatisfy { one in
			one.id.wholeMatch(of: id) != nil && !one.layout.isEmpty && one.name?.isEmpty != true
				&& one.languages.allSatisfy { $0.wholeMatch(of: code) != nil } && Set(one.languages).count == one.languages.count
		}
		guard isSound else { throw KeyboardDataError("keyboards: malformed list") }
		self.all = all
	}

	/// What to store, the same for the same keyboards.
	public func text() throws -> String {
		let encoder = JSONEncoder()
		encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
		return String(decoding: try encoder.encode(all), as: UTF8.self)
	}

	private func place(_ id: String) -> Int? { all.firstIndex { $0.id == id } }

	/// Where one of the list is; whoever changes it took it from there.
	private func placed(_ id: String) -> Int {
		guard let place = place(id) else { preconditionFailure("no keyboard \(id)") }
		return place
	}

	/// The keyboard of this id; the first when it is gone.
	public func keyboard(_ id: String) -> Keyboard { all[place(id) ?? 0] }

	// ======= Changing of keyboard =======

	/// The one some places after it, around the end of the list.
	public func keyboard(_ steps: Int, after id: String) -> Keyboard {
		let place = ((place(id) ?? 0) + steps) % all.count
		return all[place < 0 ? place + all.count : place]
	}

	/// What a field gets.
	/// - Parameter app: What its application remembers: a keyboard, the layout alone of an older version, or nothing.
	public func used(_ now: String, app: String, _ rules: Rules) -> (keyboard: Keyboard, layout: String) {
		if app.hasPrefix(rules.byApp), let place = place(String(app.dropFirst(rules.byApp.count))) { return (all[place], all[place].layout) }
		let usual = keyboard(now)
		return (usual, app.isEmpty || app.hasPrefix(rules.byApp) ? usual.layout : app)
	}

	/// What a held space bar shows, for the rows there is room for: the next one first, the one in use last.
	public func above(_ now: String, rows: Int) -> Above {
		guard all.count > 1 else { return Above(shown: [], hasAll: false) }
		let hasAll = all.count > rows
		return Above(shown: (1...(hasAll ? max(1, rows - 1) : all.count)).map { keyboard($0, after: now) }, hasAll: hasAll)
	}

	/// The row a finger is on.
	/// - Parameters:
	///   - up: How far it went up from the space bar, in heights of a key.
	///   - rows: How many are shown.
	/// - Returns: nil while it is on the space bar.
	public static func row(up: Double, rows: Int, _ rules: Rules) -> Int? {
		up < rules.rise ? nil : min(rows - 1, Int((up - rules.rise) / rules.row))
	}

	// ======= Changing the list =======

	public func isFull(_ rules: Rules) -> Bool { all.count >= rules.most }

	/// The number after the greatest: one that left is not given again while a later one is there. What reads a list lets in
	/// no other id than these, and none without a keyboard.
	private func fresh(_ rules: Rules) -> String {
		precondition(!isFull(rules), "no more keyboards")
		return "\(OwnKeyboards.mark)\(1 + all.map { Int($0.id.dropFirst(OwnKeyboards.mark.count))! }.max()!)"
	}

	/// Adds a keyboard at the end.
	@discardableResult
	public mutating func add(layout: String, languages: [String], _ rules: Rules) -> Keyboard {
		all.append(Keyboard(id: fresh(rules), layout: layout, languages: languages))
		return all[all.count - 1]
	}

	/// Adds the same keyboard after it.
	@discardableResult
	public mutating func copy(_ id: String, _ rules: Rules) -> Keyboard {
		let (place, one) = (placed(id), keyboard(id))
		all.insert(Keyboard(id: fresh(rules), layout: one.layout, languages: one.languages, name: one.name), at: place + 1)
		return all[place + 1]
	}

	/// Removes a keyboard, but never the last one.
	/// - Returns: The keyboard in use from then on.
	public mutating func remove(_ id: String, now: String) -> String {
		precondition(all.count > 1, "the last keyboard stays")
		let place = placed(id)
		all.remove(at: place)
		return id == now ? all[min(place, all.count - 1)].id : now
	}

	public mutating func move(_ id: String, to place: Int) {
		all.insert(all.remove(at: placed(id)), at: place)
	}

	/// Puts a changed keyboard in the place of the one of its id.
	public mutating func change(_ one: Keyboard) {
		all[placed(one.id)] = one
	}
}
