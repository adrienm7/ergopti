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
		/// Whether only the light application has it, which alone asks for newer words.
		let light: Bool?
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

	public struct Page: Decodable, Identifiable, Sendable {
		public let id: String
		public let title: String
		public let symbol: String
		public fileprivate(set) var rows: [Row]
		/// Whether its settings are chosen elsewhere than on a page of their own.
		public let isHidden: Bool?
	}

	/// A family of hotstrings, and whether it is on until the user chooses.
	public struct Family: Decodable, Identifiable, Sendable {
		public let id: String
		public let name: String
		public let hint: String
		public let on: Bool
		/// The language it comes with; nil for one the application carries.
		public let language: String?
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

	public private(set) var pages: [Page]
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

	/// What the pages and their search show. The settings keep every row: the light application may be installed again.
	public func shown(isComplete: Bool) -> SettingsCatalog {
		var shown = self
		if isComplete { for at in shown.pages.indices { shown.pages[at].rows.removeAll { $0.light == true } } }
		return shown
	}

	public init(json: Data) throws { self = try JSONDecoder().decode(SettingsCatalog.self, from: json) }

	/// What begins the names of the switches of the languages.
	private static let writes = "word_"

	/// The languages the user may write, in the order of their switches.
	public var languages: [String] {
		pages.flatMap(\.rows).filter { $0.id.hasPrefix(SettingsCatalog.writes) }.map { String($0.id.dropFirst(SettingsCatalog.writes.count)) }
	}

	/// The name of the switch of a language.
	public static func writes(_ language: String) -> String { writes + language }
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
		/// The themes the user likes, and those worn last, the latest first.
		var likedThemes: [String]?
		var lastThemes: [String]?
		/// The keys the user changed, by layout.
		var ownKeys: [String: Layout.Changes]?
		/// The signs the user gave to a long press, by layout, then by key.
		var held: [String: [String: String]]?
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
	/// The themes made by hand, by name.
	let ready: [String: Palette.Ready]
	/// The letters with their accents.
	public let letterAccents: [String]
	var saved: Saved

	/// - Parameter json: What `encoded()` gave, or nil before the first change.
	public init(_ catalog: SettingsCatalog, json: Data? = nil) throws {
		var rows: [String: SettingsCatalog.Row] = [:]
		var followed: [String: String] = [:]
		for row in catalog.pages.flatMap(\.rows) where row.type != .slot && row.type != .action {
			for name in Set(Mode.allCases.map { Settings.name(row, $0) }) { rows[name] = row }
			// The margin at the sides follows the space between two keys, which every mode shares.
			for mode in Mode.allCases {
				guard let other = row.follows else { continue }
				followed[Settings.name(row, mode)] = row.followsMode == true ? other + mode.rawValue : other
			}
			if row.asNarrow == true { for mode in Mode.allCases where mode.isWide { followed[Settings.name(row, mode)] = Settings.name(row, .narrow) } }
			if row.perScreen == true { followed[Settings.name(row, .split)] = Settings.name(row, .narrow) }
		}
		(self.rows, self.followed) = (rows, followed)
		ready = Dictionary(uniqueKeysWithValues: catalog.readyThemes.map { ($0.id, $0) })
		letterAccents = catalog.letterAccents
		var saved = try json.map { try JSONDecoder().decode(Saved.self, from: $0) } ?? Saved(values: [:], families: [:])
		saved.values = saved.values.filter { rows[$0.key]?.accepts($0.value) ?? false }
		self.saved = saved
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
			guard let row = rows[id], let usual = row.default else { preconditionFailure("no setting \(id)") }
			if let own = saved.values[id] { return own }
			guard let other = followed[id] else { return usual }
			if let wide = row.wideDefault, !isChosen(other) { return wide }
			return self[other]
		}
		set {
			guard let row = rows[id], row.accepts(newValue) else { preconditionFailure("setting \(id): \(newValue)") }
			// One that follows another is kept even at its default: it no longer follows.
			saved.values[id] = newValue == row.default && followed[id] == nil ? nil : newValue
			turned(id)
		}
	}

	/// The name a row is saved under, for a mode.
	public static func name(_ row: SettingsCatalog.Row, _ mode: Mode) -> String {
		row.perMode == true ? row.id + mode.rawValue : row.perScreen == true ? row.id + mode.screen.rawValue : row.id
	}

	// ======= Choices made over the keys =======

	private mutating func turned(_ id: String) {
		if id == Settings.layoutName || rows[id]?.byKeys == true { saved.turns = (saved.turns ?? [:]).merging([id: 1], uniquingKeysWith: +) }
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

	/// Changes a setting over the keys, and notes it.
	public mutating func choose(_ value: SettingsCatalog.Value, for id: String, in choices: inout Choices) {
		choices.made[id] = .init(value: value, turn: saved.turns?[id] ?? 0)
		write(value, to: id)
	}

	private mutating func write(_ value: SettingsCatalog.Value, to id: String) {
		if id == Settings.layoutName, case .text(let layout) = value { use(layout) } else if rows[id]?.accepts(value) == true {
			saved.values[id] = value
		}
	}

	/// Whether there is a setting of this name.
	func has(_ id: String) -> Bool { rows[id] != nil }

	/// Whether a setting of this name may have this value.
	func accepts(_ value: SettingsCatalog.Value, for id: String) -> Bool { rows[id]?.accepts(value) ?? false }

	/// A number before the user changes it.
	func usual(_ id: String) -> Int {
		guard case .number(let number) = rows[id]?.default else { preconditionFailure("\(id) is no number") }
		return number
	}

	/// Whether the user gave this setting a value.
	public func isChosen(_ id: String) -> Bool { saved.values[id] != nil }

	/// Puts a setting back as it was at first.
	/// - Parameter mode: The one whose value goes, when each has its own.
	public mutating func restore(_ id: String, _ mode: Mode = .narrow) {
		let names = [id, id + mode.rawValue, id + mode.screen.rawValue].filter { rows[$0] != nil }
		precondition(!names.isEmpty, "no setting \(id)")
		for name in names { saved.values[name] = nil }
	}

	/// Whether a row says something with the other settings as they are.
	public func shows(_ row: SettingsCatalog.Row) -> Bool { row.when.map(holds) ?? true }

	/// Whether what a row depends on is so.
	func holds(_ condition: SettingsCatalog.Condition) -> Bool {
		condition.holds(condition.id == Settings.layoutName ? .text(layout) : self[condition.id])
	}

	/// Whether a page leaves a row for later: most people never change it. One the user changed stays in sight.
	public func keepsBack(_ row: SettingsCatalog.Row, _ mode: Mode) -> Bool {
		row.more == true && !flag("allSettings") && !isChosen(Settings.name(row, mode))
	}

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

	/// The themes the user likes, the latest first.
	public internal(set) var likedThemes: [String] {
		get { saved.likedThemes ?? [] }
		set { saved.likedThemes = newValue.isEmpty ? nil : newValue }
	}

	/// Those worn last, the latest first.
	public internal(set) var lastThemes: [String] {
		get { saved.lastThemes ?? [] }
		set { saved.lastThemes = newValue.isEmpty ? nil : newValue }
	}

	/// Keeps a theme among those the user likes, or lets go of it.
	public mutating func like(_ theme: Palette.Ready, _ likes: Bool) {
		likedThemes = Settings.with(likedThemes, theme.id, isIn: likes, known: { ready[$0] != nil })
	}

	/// Leaves both lists, which change nothing of how a keyboard looks.
	public mutating func forgetThemes() { (saved.likedThemes, saved.lastThemes) = (nil, nil) }

	/// Puts a theme first in a list, or takes it out of it; what another version knew is skipped. The same cases judge it
	/// on Android (theme_list_vectors.json).
	static func with(_ list: [String], _ theme: String, isIn: Bool, most: Int = .max, known: (String) -> Bool) -> [String] {
		Array(((isIn ? [theme] : []) + list.filter { $0 != theme && known($0) }).prefix(most))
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

	/// The languages the user writes.
	public func written(_ catalog: SettingsCatalog) -> [String] { catalog.languages.filter { flag(SettingsCatalog.writes($0)) } }

	/// Chooses the languages of who never chose any: English, which every phone meets, and those of the phone.
	/// - Parameter phone: The languages of the phone, as iOS lists them: « en-GB ».
	public mutating func start(_ catalog: SettingsCatalog, phone: [String]) {
		let spoken = Set(phone.compactMap { Locale(identifier: $0).language.languageCode?.identifier } + ["en"])
		for language in catalog.languages { self[SettingsCatalog.writes(language)] = .flag(spoken.contains(language)) }
	}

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
		lastThemes = Settings.with(lastThemes, theme.id, isIn: true, most: Tuning.Themes.recent, known: { ready[$0] != nil })
	}

	/// Takes the three colors of a set, and leaves the others to them.
	public mutating func take(_ set: SettingsCatalog.ColorSet) {
		forgetOwnColors()
		for (id, color) in [("cBack", set.back), ("cKey", set.key), ("cHot", set.accent)] { self[id] = .text(color) }
		for id in ["cTop", "cText"] { restore(id) }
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
		saved.turns = now.turns
		for id in [Settings.layoutName] + rows.keys { turned(id) }
	}

	/// Everything as it was at first; what was forgotten stays so.
	public mutating func reset() {
		saved = Saved(
			values: [:], families: [:], forgotten: saved.forgotten, forgottenAddresses: saved.forgottenAddresses,
			forgottenCopies: saved.forgottenCopies, forgottenTouches: saved.forgottenTouches, forgottenStatistics: saved.forgottenStatistics, turns: saved.turns)
		for id in [Settings.layoutName] + rows.keys { turned(id) }
	}
}
