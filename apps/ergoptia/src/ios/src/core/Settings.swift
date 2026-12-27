// apps/ergoptia/src/ios/src/core/Settings.swift

import Foundation

/// The settings as make-resources.mjs puts them together from data/settings.toml and from the data both phones share.
public struct SettingsCatalog: Decodable, Sendable {
	/// What a setting holds.
	public enum Value: Codable, Hashable, Sendable {
		case flag(Bool)
		case number(Int)
		case text(String)

		public init(from decoder: Decoder) throws {
			let box = try decoder.singleValueContainer()
			if let flag = try? box.decode(Bool.self) {
				self = .flag(flag)
			} else if let number = try? box.decode(Int.self) {
				self = .number(number)
			} else {
				self = .text(try box.decode(String.self))
			}
		}

		public func encode(to encoder: Encoder) throws {
			var box = encoder.singleValueContainer()
			switch self {
			case .flag(let flag): try box.encode(flag)
			case .number(let number): try box.encode(number)
			case .text(let text): try box.encode(text)
			}
		}
	}

	public enum Kind: String, Decodable, Sendable {
		case `switch`, choice, slider, text
		/// A button, which holds nothing.
		case action
	}

	/// Shows a row only while another setting has one of these values, or none of those.
	public struct Condition: Decodable, Sendable {
		public let id: String
		let `in`: [Value]?
		let notIn: [Value]?

		func holds(_ value: Value) -> Bool { `in`?.contains(value) ?? true && !(notIn?.contains(value) ?? false) }
	}

	/// One setting and its row.
	public struct Row: Decodable, Identifiable, Sendable {
		public let id: String
		public let type: Kind
		/// Nil for a button.
		public let `default`: Value?
		/// The setting whose value this one takes until the user chooses.
		let follows: String?
		/// The settings a button puts back.
		public let restores: [String]?
		public let label: String
		public let help: String?
		/// The choices, and how each is called.
		public let values: [Value]?
		public let names: [String]?
		public let min: Int?
		public let max: Int?
		public let step: Int?
		public let unit: String?
		public let needs: [String]?
		public let when: Condition?

		/// The values to choose from, each with its name.
		public var choices: [(value: Value, name: String)] { Array(zip(values ?? [], names ?? [])) }

		/// Whether a value may be stored: a file of another version may hold what this one no longer offers.
		func accepts(_ value: Value) -> Bool {
			switch (type, value) {
			case (.switch, .flag), (.text, .text): return true
			case (.choice, _): return values?.contains(value) ?? false
			case (.slider, .number(let number)): return number >= (min ?? number) && number <= (max ?? number)
			default: return false
			}
		}
	}

	public struct Page: Decodable, Identifiable, Sendable {
		public let id: String
		public let title: String
		public let symbol: String
		public let rows: [Row]
	}

	/// A family of hotstrings, and whether it is on until the user chooses.
	public struct Family: Decodable, Identifiable, Sendable {
		public let id: String
		public let name: String
		public let hint: String
		public let on: Bool
	}

	public let pages: [Page]

	public init(json: Data) throws { self = try JSONDecoder().decode(SettingsCatalog.self, from: json) }
}

/// The settings in force: what the user chose, else the defaults of the catalog.
public struct Settings: Sendable {
	/// The layout until the user chooses.
	public static let usualLayout = "ergopti"
	private static let mostRecent = 10

	private struct Saved: Codable {
		var layout: String?
		var values: [String: SettingsCatalog.Value]
		var families: [String: Bool]
		var hotstrings: [Own]?
		var forgotten: Date?
		var recent: [String]?
	}

	/// A hotstring of the user's own.
	public struct Own: Codable, Equatable, Hashable, Sendable {
		public var trigger: String
		public var output: String

		public init(trigger: String, output: String) {
			self.trigger = trigger
			self.output = output
		}
	}

	private let rows: [String: SettingsCatalog.Row]
	private var saved: Saved

	/// - Parameter json: What `encoded()` gave, or nil before the first change.
	public init(_ catalog: SettingsCatalog, json: Data? = nil) throws {
		let rows = Dictionary(uniqueKeysWithValues: catalog.pages.flatMap(\.rows).map { ($0.id, $0) })
		self.rows = rows
		var saved = try json.map { try JSONDecoder().decode(Saved.self, from: $0) } ?? Saved(values: [:], families: [:])
		saved.values = saved.values.filter { rows[$0.key]?.accepts($0.value) ?? false }
		self.saved = saved
	}

	public func encoded() throws -> Data { try JSONEncoder().encode(saved) }

	/// A setting by its name in the catalog; a name the catalog lacks is a mistake of the code.
	public subscript(_ id: String) -> SettingsCatalog.Value {
		get {
			guard let row = rows[id], let usual = row.default else { preconditionFailure("no setting \(id)") }
			return saved.values[id] ?? row.follows.map { self[$0] } ?? usual
		}
		set {
			guard let row = rows[id], row.accepts(newValue) else { preconditionFailure("setting \(id): \(newValue)") }
			saved.values[id] = newValue == row.default && row.follows == nil ? nil : newValue
		}
	}

	/// Puts a setting back as it was at first.
	public mutating func restore(_ id: String) {
		precondition(rows[id] != nil, "no setting \(id)")
		saved.values[id] = nil
	}

	/// Whether a row says something with the other settings as they are.
	public func shows(_ row: SettingsCatalog.Row) -> Bool { row.when.map { $0.holds(self[$0.id]) } ?? true }

	public func flag(_ id: String) -> Bool {
		guard case .flag(let flag) = self[id] else { preconditionFailure("\(id) is no switch") }
		return flag
	}

	public func number(_ id: String) -> Int {
		guard case .number(let number) = self[id] else { preconditionFailure("\(id) is no number") }
		return number
	}

	public func text(_ id: String) -> String {
		guard case .text(let text) = self[id] else { preconditionFailure("\(id) is no text") }
		return text
	}

	/// A choice as the type that names its values.
	public func choice<Choice: RawRepresentable>(_ id: String) -> Choice where Choice.RawValue == String {
		guard let choice = Choice(rawValue: text(id)) else { preconditionFailure("\(id): unknown choice \(text(id))") }
		return choice
	}

	public var layout: String {
		get { saved.layout ?? Settings.usualLayout }
		set {
			saved.recent = [newValue] + recentLayouts.filter { $0 != newValue }.prefix(Settings.mostRecent - 1)
			saved.layout = newValue
		}
	}

	/// The layouts used, the last one first.
	public var recentLayouts: [String] { saved.recent ?? [layout] }

	public var hotstrings: [Own] {
		get { saved.hotstrings ?? [] }
		set { saved.hotstrings = newValue }
	}

	/// Whether a hotstring family is on.
	public func isOn(_ family: SettingsCatalog.Family) -> Bool { saved.families[family.id] ?? family.on }

	public mutating func set(family: String, _ isOn: Bool) { saved.families[family] = isOn }

	/// When the user asked to forget the words learned. Only the keyboard holds them: it forgets what is older.
	public var forgotten: Date? {
		get { saved.forgotten }
		set { saved.forgotten = newValue }
	}

	/// Everything as it was at first; the words forgotten stay so.
	public mutating func reset() { saved = Saved(values: [:], families: [:], forgotten: saved.forgotten) }
}
