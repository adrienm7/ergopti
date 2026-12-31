// apps/ergoptia/src/ios/src/core/InUse.swift

import Foundation

/// The keyboards of the user in the settings. Who has one keyboard keeps no list: its layout and its languages are the
/// settings they always were, so that nothing changes for them and an older backup still says it all. From the second one
/// on, the list tells the layout and the languages, and whatever asks the settings for them gets those of the keyboard in use.
extension Settings {
	/// The list, and which one is in use, as both phones call them in a backup and in what is chosen over the keys.
	public static let (keyboardsName, keyboardName) = ("keyboards", "keyboard")
	/// What begins the action that goes to one keyboard of the list.
	static let givenKeyboard = "keyboard="
	/// What the keyboard may change though no row holds it.
	static let aside = [layoutName, keyboardsName, keyboardName]
	/// The switch of a space bar that always tells the keyboard.
	static let toldName = "keyboardTold"
	/// What begins the name of the switch of each language, for who has no list.
	static let languagePrefix = "word_"

	/// The language a switch is of, or nil for any other setting.
	static func language(_ id: String) -> String? { id.hasPrefix(languagePrefix) ? String(id.dropFirst(languagePrefix.count)) : nil }

	/// Whether the user made a list.
	public var hasKeyboards: Bool { list != nil }

	/// Whether the list decides of a setting, or gives it a reason to be: the keyboards of a list tell their languages, and
	/// only a list makes them worth telling apart.
	func isLeftToKeyboards(_ id: String) -> Bool { hasKeyboards ? Settings.language(id) != nil : id == Settings.toldName }

	/// The languages this keyboard has words of.
	public var worded: [String] { keyboardRules.languages.map(\.id).filter { has(Settings.languagePrefix + $0) } }

	/// The keyboards; who never made a list has one. What is changed there is kept by `keep`.
	public var keyboards: OwnKeyboards {
		list ?? OwnKeyboards(layout: layout, languages: worded.filter { flag(Settings.languagePrefix + $0) })
	}

	/// The one in use.
	public var keyboard: OwnKeyboards.Keyboard { keyboards.keyboard(saved.keyboard ?? "") }

	/// Keeps the keyboards, and which one is in use, as the app changes them. One keyboard without a name goes back to the
	/// settings of old, when they can tell its languages.
	public mutating func keep(_ keyboards: OwnKeyboards, now: String) {
		let (one, worded) = (keyboards.keyboard(now), worded)
		let isPlain = keyboards.all.count == 1 && one.name == nil && one.languages.allSatisfy(worded.contains)
		let before = keyboard
		list = isPlain ? nil : keyboards
		saved.keyboard = isPlain ? nil : one.id
		if isPlain { for language in worded { self[Settings.languagePrefix + language] = .flag(one.languages.contains(language)) } }
		if one.layout != before.layout { use(one.layout) }
		turned(Settings.layoutName)
		turned(Settings.keyboardsName)
		// What was put to use over the keys goes on, but for another one chosen in the app.
		if one.id != before.id { turned(Settings.keyboardName) }
	}

	/// Puts one of the list to use.
	mutating func take(keyboard id: String) {
		guard let list else { return }
		saved.keyboard = list.keyboard(id).id
		use(keyboard.layout)
	}

	/// Reads a list that a backup or the keys gave.
	/// - Returns: Whether it was one.
	@discardableResult
	mutating func take(keyboards text: String) -> Bool {
		guard let read = try? OwnKeyboards(text: text, keyboardRules) else { return false }
		list = read
		return true
	}

	/// The list once the keyboard in use has another layout.
	func keyboards(with layout: String) -> OwnKeyboards {
		var (all, one) = (keyboards, keyboard)
		one.layout = layout
		all.change(one)
		return all
	}

	/// The actions that go to one keyboard of the list, each with the id of that keyboard.
	public var keyboardActions: [(value: SettingsCatalog.Value, keyboard: OwnKeyboards.Keyboard)] {
		(list?.all ?? []).map { (.text(Settings.action(to: $0)), $0) }
	}

	/// The action that goes to a keyboard.
	public static func action(to keyboard: OwnKeyboards.Keyboard) -> String { givenKeyboard + keyboard.id }

	/// Whether an action goes to a keyboard, there or gone: a backup may bring one before its list.
	static func goesToKeyboard(_ value: SettingsCatalog.Value) -> Bool {
		if case .text(let action) = value { action.hasPrefix(givenKeyboard) && action.count > givenKeyboard.count } else { false }
	}

	/// Each letter, then the accents a long press offers: those of the languages of the keyboard in use first.
	public var letterAccents: [String] {
		guard hasKeyboards else { return everyoneAccents }
		return everyoneAccents.map { keyboard.accents($0, keyboardRules.languages) }
	}

	/// Whether a family of hotstrings is on and of use here: one of another language waits for a keyboard that writes it.
	func isUsed(_ family: SettingsCatalog.Family) -> Bool { isOn(family) && (!hasKeyboards || keyboard.serves(family.language)) }

	/// The languages of the keyboard in use, for who has several.
	public var spoken: [String] { hasKeyboards ? keyboard.languages : [] }

	/// Which names of an emoji the words of the keyboard in use may be, by their place, or nil for all.
	public var emojiNames: Set<Int>? {
		guard hasKeyboards else { return nil }
		return Set(keyboardRules.languages.indices.filter { keyboard.languages.contains(keyboardRules.languages[$0].id) })
	}

	/// The languages of a keyboard as they are said.
	public static func names(of keyboard: OwnKeyboards.Keyboard) -> [String] { keyboard.languages.map(LayoutList.name(ofLanguage:)) }
}

/// The keyboards shown above a space bar held still: the finger slides up to one, and lifts there. Each row stands where
/// the finger has to be for it, so that nothing has to be learned.
public struct AboveSpace: Sendable {
	public let above: OwnKeyboards.Above
	/// The row of the finger, or nil while it is on the space bar.
	public private(set) var place: Int?
	/// Whether it went up once: back on the space bar, it then changes its mind and writes nothing.
	public private(set) var hasLeft = false
	private let middle, key: Double
	private let rules: OwnKeyboards.Rules

	/// - Parameters:
	///   - middle: How far the middle of the space bar is under the top of the keys.
	///   - key: How high a key is.
	public init?(_ settings: Settings, middle: Double, key: Double) {
		rules = settings.keyboardRules
		let rows = Int((middle / key - rules.rise) / rules.row)
		(above, self.middle, self.key) = (settings.keyboards.above(settings.keyboard.id, rows: rows), middle, key)
		if above.shown.isEmpty { return nil }
	}

	/// How many rows there are, that of the whole list with them.
	public var count: Int { above.shown.count + (above.hasAll ? 1 : 0) }

	/// Where a row stands under the top of the keys.
	public func row(_ place: Int) -> (top: Double, bottom: Double) {
		let bottom = middle - (rules.rise + rules.row * Double(place)) * key
		return (bottom - rules.row * key, bottom)
	}

	/// Follows the finger.
	/// - Returns: Whether it is on another row.
	public mutating func move(to y: Double) -> Bool {
		let now = OwnKeyboards.row(up: (middle - y) / key, rows: count, rules)
		if now == place { return false }
		place = now
		if now != nil { hasLeft = true }
		return true
	}

	/// The keyboard of the row, or nil for the whole list.
	public var chosen: OwnKeyboards.Keyboard? { place.flatMap { $0 < above.shown.count ? above.shown[$0] : nil } }
}
