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
			// Most are texts, and each wrong guess makes an error to throw away.
			if let text = try? box.decode(String.self) {
				self = .text(text)
			} else if let flag = try? box.decode(Bool.self) {
				self = .flag(flag)
			} else {
				self = .number(try box.decode(Int.self))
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
		/// The keys of a row, a text that has a page of its own.
		case row
		/// « #6cb6ff », or an empty text for the one the theme gives.
		case color
		/// A button, which holds nothing.
		case action
		/// What only code can draw, for instance a list of colors: the page calls it by its id.
		case slot
		/// What iOS lacks and the other phone has.
		case missing
		/// A line that leads to the place of another setting.
		case link
	}

	/// What the keyboard learned from the user, and the app can only ask it to forget.
	public enum Kept: String, Decodable, Sendable {
		case words, addresses, copies, touches, statistics
	}

	/// Shows a row only while another setting has one of these values, or none of those.
	public struct Condition: Decodable, Sendable {
		public let id: String
		let `in`: [Value]?
		let notIn: [Value]?
		/// What it asks for besides.
		let and: [Condition]?

		func holds(_ value: Value) -> Bool { `in`?.contains(value) ?? true && !(notIn?.contains(value) ?? false) }
	}

	/// One setting and its row.
	public struct Row: Decodable, Identifiable, Sendable {
		public let id: String
		public let type: Kind
		/// Nil for a button.
		public let `default`: Value?
		/// The settings a button puts back.
		public let restores: [String]?
		/// What it makes the keyboard forget instead.
		public let forgets: Kept?
		public let label: String
		public let help: String?
		/// The choices, and how each is called.
		public let values: [Value]?
		public let names: [String]?
		/// Values it may have besides, which are offered elsewhere than in its list, and how each is called.
		let alsoValues: [Value]?
		let alsoNames: [String]?
		public let min: Int?
		public let max: Int?
		public let step: Int?
		public let unit: String?
		public let needs: [String]?
		public let when: Condition?
		/// Why iOS lacks it, for a row of type « missing »: it stays at its place, grayed.
		public let reason: String?
		/// For a link, the row it leads to and the page of that row.
		public let to: String?
		public let page: String?
		/// Whether its page keeps it for who asks for more.
		public let more: Bool?
		/// Whether each way to show the keyboard (`Mode`) has a value of its own.
		public let perMode: Bool?
		/// Whether both ways of a wide screen have the value of the narrow one until they have their own.
		let asNarrow: Bool?
		/// Whether a narrow and a wide screen each have a value of their own, the wide one that of the narrow one at first.
		public let perScreen: Bool?
		/// Whether it can also be changed over the keys.
		let byKeys: Bool?
		/// The row that changes it, for one of a hidden page.
		let setBy: String?
		/// What a wide screen has while the user chose for neither.
		let wideDefault: Value?
		/// The setting whose value this one has until the user changes it, that of the same mode when `followsMode`.
		public let follows: String?
		let followsMode: Bool?

		/// Whether it has more than one value: one for each mode, or for each screen.
		var isSplit: Bool { perMode == true || perScreen == true }

		/// Whether it is a setting, whose value is kept.
		public var holdsValue: Bool {
			switch type {
			case .slot, .action, .missing, .link: return false
			case .switch, .choice, .slider, .text, .row, .color: return true
			}
		}

		/// The values to choose from, each with its name.
		public var choices: [(value: Value, name: String)] { Array(zip(values ?? [], names ?? [])) }

		/// The same with the value in force, when it is one that is offered elsewhere.
		public func choices(with value: Value) -> [(value: Value, name: String)] {
			choices + zip(alsoValues ?? [], alsoNames ?? []).filter { $0.0 == value }.map { ($0.0, $0.1) }
		}

		/// Whether a value may be stored: a file of another version may hold what this one no longer offers.
		func accepts(_ value: Value) -> Bool {
			switch (type, value) {
			case (.switch, .flag), (.text, .text), (.row, .text): return true
			case (.choice, _): return values!.contains(value) || alsoValues?.contains(value) ?? false
			case (.color, .text(let text)): return text.isEmpty || Tone(hex: String(text.dropFirst())).map { $0.hex == text } ?? false
			case (.slider, .number(let number)): return number >= min! && number <= max!
			default: return false
			}
		}
	}

	/// Rows of one subject, under its name.
	public struct Section: Decodable, Identifiable, Sendable {
		public let id: String
		public let title: String
		public let help: String?
		/// The words of every day that find its rows.
		public let words: String?
		public let rows: [Row]
	}

	/// A page of the menu. Both phones have the same, in the same order: one that iOS lacks says why.
	public struct Page: Decodable, Identifiable, Sendable {
		public let id: String
		public let title: String
		public let help: String?
		/// The words of every day that find it.
		public let words: String?
		public let symbol: String
		/// The page of the menu under which it stands, itself for one of the menu.
		public let part: String?
		public let sections: [Section]
		/// Why iOS has none, for a page of the other phone.
		public let reason: String?
		/// Whether code draws all of it: its rows are there for the search.
		public let isCode: Bool?
		/// Whether its settings are chosen elsewhere than on a page of their own.
		public let isHidden: Bool?

		public var rows: [Row] { sections.flatMap(\.rows) }
	}

	/// A family of hotstrings, and whether it is on until the user chooses.
	public struct Family: Decodable, Identifiable, Sendable {
		public let id: String
		public let name: String
		public let hint: String
		public let on: Bool
	}

	/// A color to try as the accent.
	public struct Accent: Decodable, Hashable, Sendable {
		public let color: String
		public let name: String
	}

	/// Three colors that go together: background, keys and accent.
	public struct ColorSet: Decodable, Hashable, Sendable {
		public let back, key, accent: String
	}

	/// What the ready-made themes are listed under.
	public struct ThemeGroup: Decodable, Identifiable, Sendable {
		public let id: String
		public let name: String
	}

	public let pages: [Page]
	public let situations: Situations
	/// The page each button of the bar has its setting on, by the number of the button.
	public let buttons: [String]
	public let accents: [Accent]
	public let sets: [ColorSet]
	public let themeGroups: [ThemeGroup]
	public let readyThemes: [Palette.Ready]
	public let profiles: [Profile]
	/// Each letter, then its accents that a long press offers.
	public let letterAccents: [String]
	/// What may stand in a row of keys, and the rows ready to be taken.
	public let actions: [RowKeys.Action]
	public let rows: [RowKeys.Model]

	public init(json: Data) throws { self = try JSONDecoder().decode(SettingsCatalog.self, from: json) }
}

/// The three ways to show the keyboard, each with sizes of its own: a narrow screen, then two for a wide one. Their
/// names end the names of these settings, as on Android.
public enum Mode: String, CaseIterable, Sendable {
	case narrow = "Fold"
	case split = "Open"
	case whole = "Whole"

	public var isWide: Bool { self != .narrow }

	/// How the pages of settings call it.
	public var title: String {
		switch self {
		case .narrow: return "Écran étroit"
		case .split: return "Deux mains"
		case .whole: return "Fusionné"
		}
	}

	/// The one that holds what both ways of a wide screen share.
	var screen: Mode { isWide ? .split : .narrow }
}

/// The settings in force: what the user chose, else the defaults of the catalog.
public struct Settings: Equatable, Sendable {
	/// The layout until the user chooses.
	public static let usualLayout = "ergopti"
	private static let mostRecent = 10

	/// The name of the choice of the layout, on which rows depend though no row holds it.
	public static let layoutName = "layout"

	struct Saved: Codable, Equatable, Sendable {
		var layout: String?
		var values: [String: SettingsCatalog.Value]
		var families: [String: Bool]
		var hotstrings: [Own]?
		/// When the user asked to forget the words learned, and the addresses.
		var forgotten: Date?
		var forgottenAddresses: Date?
		/// The same for the private copies.
		var forgottenCopies: Date?
		/// The same for where the fingers fall.
		var forgottenTouches: Date?
		/// The same for the typing statistics.
		var forgottenStatistics: Date?
		/// How many times the app gave a value to each setting that the keyboard may change too.
		var turns: [String: Int]?
		/// The layouts used last, the last one first.
		var recent: [String]?
		/// The keys the user changed, by layout.
		var ownKeys: [String: Layout.Changes]?
		/// The signs the user gave to a long press, by layout, then by key.
		var held: [String: [String: String]]?
		/// Which config.toml these came from, or were written to: another one is read before anything else.
		var config: String?
		/// What a file of Android gave and iOS has no use for, which the next file gives back.
		var foreign: [String: SettingsCatalog.Value]?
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

	/// Every setting by the name it is saved under: one for each mode when each has its own.
	private let rows: [String: SettingsCatalog.Row]
	/// What each setting has until the user changes it, when that is another setting and not its default.
	private let followed: [String: String]
	/// Where the keyboard may be, and where it is now: a general value gives way to the exception made there.
	public let situations: Situations
	var now: [String] = []
	/// What a situation has instead of the general value until the user chooses there.
	private let usualThere: [String: SettingsCatalog.Value]
	private let excepted: Set<String>
	/// The themes made by hand, by name.
	let ready: [String: Palette.Ready]
	/// The letters with their accents.
	public let letterAccents: [String]
	var saved: Saved

	/// - Parameter json: What `encoded()` gave, or nil before the first change.
	public init(_ catalog: SettingsCatalog, json: Data? = nil) throws {
		var rows: [String: SettingsCatalog.Row] = [:]
		var followed: [String: String] = [:]
		let all = catalog.pages.flatMap(\.rows)
		rows.reserveCapacity(all.count * 2)
		for row in all where row.holdsValue {
			// Most rows have one value for every mode, and this is read before the keyboard shows.
			rows[Settings.name(row, .narrow)] = row
			guard row.isSplit || row.follows != nil else { continue }
			for mode in Mode.allCases where row.isSplit { rows[Settings.name(row, mode)] = row }
			// The margin at the sides follows the space between two keys, which every mode shares.
			for mode in Mode.allCases {
				guard let other = row.follows else { continue }
				followed[Settings.name(row, mode)] = row.followsMode == true ? other + mode.rawValue : other
			}
			if row.asNarrow == true { for mode in Mode.allCases where mode.isWide { followed[Settings.name(row, mode)] = Settings.name(row, .narrow) } }
			if row.perScreen == true { followed[Settings.name(row, .split)] = Settings.name(row, .narrow) }
		}
		situations = catalog.situations
		excepted = Set(situations.rows)
		usualThere = Dictionary(uniqueKeysWithValues: situations.usual.map { [situations] in (situations.key($0.situation, $0.setting), $0.value) })
		(self.rows, self.followed) = (rows, followed)
		ready = Dictionary(uniqueKeysWithValues: catalog.readyThemes.map { ($0.id, $0) })
		letterAccents = catalog.letterAccents
		saved = try json.map { try JSONDecoder().decode(Saved.self, from: $0) } ?? Saved(values: [:], families: [:])
		for (id, value) in saved.values where !accepts(value, for: id) { saved.values[id] = nil }
	}

	public func encoded() throws -> Data {
		let encoder = JSONEncoder()
		// The same settings always make the same file.
		encoder.outputFormatting = .sortedKeys
		return try encoder.encode(saved)
	}

	/// Whether the user chose the same: every one comes from the catalog the app carries.
	public static func == (a: Settings, b: Settings) -> Bool { a.saved == b.saved }

	/// A setting by its name in the catalog; a name the catalog lacks is a mistake of the code.
	public subscript(_ id: String) -> SettingsCatalog.Value {
		get {
			guard let row = row(id), let usual = row.default else { preconditionFailure("no setting \(id)") }
			let id = there(id)
			if let own = saved.values[id] ?? usualThere[id] { return own }
			guard let other = followed(id) else { return usual }
			if let wide = row.wideDefault, !isChosen(other) { return wide }
			return self[other]
		}
		set {
			guard let row = row(id), row.accepts(newValue) else { preconditionFailure("setting \(id): \(newValue)") }
			// One that follows another is kept even at its default: it no longer follows.
			saved.values[id] = newValue == row.default && followed(id) == nil ? nil : newValue
			turned(id)
		}
	}

	/// The name a row is saved under, for a mode.
	public static func name(_ row: SettingsCatalog.Row, _ mode: Mode) -> String {
		row.perMode == true ? row.id + mode.rawValue : row.perScreen == true ? row.id + mode.screen.rawValue : row.id
	}

	// ======= Choices made over the keys =======

	private mutating func turned(_ id: String) {
		if id == Settings.layoutName || row(id)?.byKeys == true { saved.turns = (saved.turns ?? [:]).merging([id: 1], uniquingKeysWith: +) }
	}

	/// What the user chose over the keys. iOS lets a keyboard without full access write nowhere but in its own folder: the
	/// app never sees these, and one of them ends when the app gives its setting a value again.
	public struct Choices: Codable, Sendable {
		fileprivate struct Choice: Codable, Sendable {
			let value: SettingsCatalog.Value
			/// How many values the app had given then.
			let turn: Int
		}

		fileprivate var made: [String: Choice] = [:]

		public init() {}
	}

	/// Follows what the user chose over the keys.
	public mutating func follow(_ choices: Choices) {
		for (id, choice) in choices.made where choice.turn == saved.turns?[id] ?? 0 { write(choice.value, to: id) }
	}

	/// The setting a stored exception is a value of. Nothing holds their names: made for each opening of the keyboard, the
	/// hundreds of them slowed it.
	private func general(_ id: String) -> String? {
		guard let (place, setting) = situations.parts(id), excepted.contains(setting) else { return nil }
		return situations.situations.contains { $0.id == place } ? setting : nil
	}

	/// The row of a value; an exception is a value of the same row.
	private func row(_ id: String) -> SettingsCatalog.Row? { rows[id] ?? general(id).flatMap { rows[$0] } }

	/// The setting whose value this one has until the user changes it.
	private func followed(_ id: String) -> String? { rows[id] == nil ? general(id) : followed[id] }

	/// The name of the value in force where the keyboard is: that of its exception, when there is one.
	private func there(_ id: String) -> String {
		guard !now.isEmpty, excepted.contains(id) else { return id }
		return now.lazy.map { [situations] in situations.key($0, id) }.first { saved.values[$0] != nil || usualThere[$0] != nil } ?? id
	}

	/// Changes a setting over the keys, and notes it: the exception made where the keyboard is, or the general value.
	public mutating func choose(_ value: SettingsCatalog.Value, for id: String, in choices: inout Choices) {
		let id = there(id)
		choices.made[id] = .init(value: value, turn: saved.turns?[id] ?? 0)
		write(value, to: id)
	}

	private mutating func write(_ value: SettingsCatalog.Value, to id: String) {
		if id == Settings.layoutName, case .text(let layout) = value { use(layout) } else if row(id)?.accepts(value) == true {
			saved.values[id] = value
		}
	}

	/// Every setting, by the name it is saved under.
	var ids: [String] { rows.keys + situations.situations.flatMap { place in situations.rows.map { situations.key(place.id, $0) } } }

	/// A text before the user changes it; nil for what is no text.
	func usualText(_ id: String) -> String? {
		guard case .text(let text) = row(id)?.default else { return nil }
		return text
	}

	/// Ends what was chosen over the keys for each setting that has another value than before.
	mutating func noteTurns(since before: Settings) {
		if layout != before.layout { turned(Settings.layoutName) }
		for id in ids where saved.values[id] != before.saved.values[id] { turned(id) }
	}

	/// Whether there is a setting of this name.
	func has(_ id: String) -> Bool { row(id) != nil }

	/// Whether a setting of this name may have this value.
	func accepts(_ value: SettingsCatalog.Value, for id: String) -> Bool { row(id)?.accepts(value) ?? false }

	/// A number before the user changes it.
	func usual(_ id: String) -> Int {
		guard case .number(let number) = row(id)?.default else { preconditionFailure("\(id) is no number") }
		return number
	}

	/// Whether a value is what a situation has by itself.
	func isUsualThere(_ value: SettingsCatalog.Value, _ id: String) -> Bool { usualThere[id] == value }

	/// Whether the user gave this setting a value.
	public func isChosen(_ id: String) -> Bool { saved.values[id] != nil }

	/// Puts a setting back as it was at first.
	/// - Parameter mode: The one whose value goes, when each has its own.
	public mutating func restore(_ id: String, _ mode: Mode = .narrow) {
		let names = [id, id + mode.rawValue, id + mode.screen.rawValue].filter(has)
		precondition(!names.isEmpty, "no setting \(id)")
		for name in names { saved.values[name] = nil }
	}

	/// Whether a row says something with the other settings as they are.
	public func shows(_ row: SettingsCatalog.Row) -> Bool { row.when.map(holds) ?? true }

	/// Whether what a row depends on is so.
	func holds(_ condition: SettingsCatalog.Condition) -> Bool {
		failing(condition) == nil
	}

	/// The first part of a condition that is not so, or nil.
	func failing(_ condition: SettingsCatalog.Condition) -> SettingsCatalog.Condition? {
		([condition] + (condition.and ?? [])).first { !$0.holds($0.id == Settings.layoutName ? .text(layout) : self[$0.id]) }
	}

	/// Whether a page leaves a row for later: most people never change it. One the user changed stays in sight.
	public func keepsBack(_ row: SettingsCatalog.Row, _ mode: Mode) -> Bool {
		row.more == true && !flag("allSettings") && !isChosen(Settings.name(row, mode))
	}

	/// From this width a screen counts as open, in points: an iPad, or a phone on its side.
	var wide: Double { Double(number(Situations.from)) }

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
			use(newValue)
			turned(Settings.layoutName)
		}
	}

	private mutating func use(_ layout: String) {
		saved.recent = [layout] + recentLayouts.filter { $0 != layout }.prefix(Settings.mostRecent - 1)
		saved.layout = layout
	}

	/// The layouts used, the last one first.
	public internal(set) var recentLayouts: [String] {
		get { saved.recent ?? [saved.layout ?? Settings.usualLayout] }
		set { saved.recent = newValue }
	}

	public var hotstrings: [Own] {
		get { saved.hotstrings ?? [] }
		set { saved.hotstrings = newValue }
	}

	/// The keys the user changed in a layout.
	public func ownKeys(_ layout: String) -> Layout.Changes { saved.ownKeys?[layout] ?? [:] }

	/// Changes a key of a layout, or gives it back what the layout has for it.
	public mutating func change(_ code: String, of layout: String, to values: [String?]?) {
		var keys = ownKeys(layout)
		keys[code] = values
		var all = saved.ownKeys ?? [:]
		all[layout] = keys.isEmpty ? nil : keys
		saved.ownKeys = all
	}

	/// Forgets every key changed in a layout.
	public mutating func forgetKeys(of layout: String) { saved.ownKeys?[layout] = nil }

	/// The signs the user gave to the long press of the keys of a layout, parted by spaces.
	public func held(_ layout: String) -> [String: String] { saved.held?[layout] ?? [:] }

	/// Gives signs to the long press of a key, or its first ones back.
	public mutating func hold(_ code: String, of layout: String, _ signs: String?) {
		var keys = held(layout)
		keys[code] = signs.map { Held.parted($0).joined(separator: " ") }
		var all = saved.held ?? [:]
		all[layout] = keys.isEmpty ? nil : keys
		saved.held = all
	}

	/// Gives back to the keys of a layout the first signs of their long press.
	public mutating func forgetHeld(of layout: String) { saved.held?[layout] = nil }

	/// Whether a hotstring family is on.
	public func isOn(_ family: SettingsCatalog.Family) -> Bool { saved.families[family.id] ?? family.on }

	public mutating func set(family: String, _ isOn: Bool) { saved.families[family] = isOn }

	/// The theme to wear: the one of the night while the system is dark, when the user chose one.
	func theme(isDark: Bool) -> String {
		let night = text("themeNight")
		return isDark && !night.isEmpty ? night : text("theme")
	}

	/// Wears a ready-made theme, with its own accent.
	public mutating func wear(_ theme: Palette.Ready) {
		self["theme"] = .text(theme.id)
		restore("cHot")
	}

	/// Takes the three colors of a set, and leaves the others to them.
	public mutating func take(_ set: SettingsCatalog.ColorSet) {
		self["theme"] = .text(Palette.Theme.custom.rawValue)
		for (id, color) in [("cBack", set.back), ("cKey", set.key), ("cHot", set.accent)] { self[id] = .text(color) }
		for id in ["cTop", "cFn", "cText", "cEnter"] { restore(id) }
	}

	/// Which config.toml these settings came from, or were last written to; nil from a version that wrote none.
	public var config: String? {
		get { saved.config }
		set { saved.config = newValue }
	}

	/// When the user asked to forget the words learned. Only the keyboard holds them: it forgets what is older.
	public var forgotten: Date? {
		get { saved.forgotten }
		set { saved.forgotten = newValue }
	}

	/// The same for the addresses typed.
	public var forgottenAddresses: Date? {
		get { saved.forgottenAddresses }
		set { saved.forgottenAddresses = newValue }
	}

	/// The same for the private copies.
	public var forgottenCopies: Date? {
		get { saved.forgottenCopies }
		set { saved.forgottenCopies = newValue }
	}

	/// The same for where the fingers fall.
	public var forgottenTouches: Date? {
		get { saved.forgottenTouches }
		set { saved.forgottenTouches = newValue }
	}

	/// The same for the typing statistics.
	public var forgottenStatistics: Date? {
		get { saved.forgottenStatistics }
		set { saved.forgottenStatistics = newValue }
	}

	/// Takes all the choices of other settings. What was forgotten stays so, and nothing chosen over the keys comes back.
	public mutating func replace(by other: Settings) {
		let now = saved
		saved = other.saved
		(saved.forgotten, saved.forgottenAddresses, saved.forgottenCopies) = (now.forgotten, now.forgottenAddresses, now.forgottenCopies)
		(saved.forgottenStatistics, saved.forgottenTouches) = (now.forgottenStatistics, now.forgottenTouches)
		(saved.turns, saved.config) = (now.turns, now.config)
		for id in [Settings.layoutName] + ids { turned(id) }
	}

	/// Everything as it was at first; what was forgotten stays so.
	public mutating func reset() {
		saved = Saved(
			values: [:], families: [:], forgotten: saved.forgotten, forgottenAddresses: saved.forgottenAddresses,
			forgottenCopies: saved.forgottenCopies, forgottenTouches: saved.forgottenTouches, forgottenStatistics: saved.forgottenStatistics, turns: saved.turns, config: saved.config)
		for id in [Settings.layoutName] + ids { turned(id) }
	}
}
