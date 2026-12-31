// apps/ergoptia/src/ios/src/core/ThemeText.swift

import Foundation

/// A theme as one line of text, to send to someone or to keep: « theme-clavier:1 fond=0c1927 haut=15324d … », which the
/// Android keyboard writes and reads too. Reading takes what comes from anyone, so it only accepts the names below, a
/// color for a color and a choice of this version for a choice.
public struct ThemeText: Equatable, Sendable {
	/// Not the name of the app: a theme sent today must still be read if that name changes.
	private static let begins = "theme-clavier:1 "
	/// Longer than any theme: what is pasted may be a whole page.
	private static let longest = Tuning.ThemeText.longest
	private static let digits = Tuning.ThemeText.digits
	private static let longestNumber = Tuning.ThemeText.longestNumber
	/// The colors, by the name the text gives them and the setting that holds them.
	private static let colors = [
		("fond", "cBack"), ("haut", "cTop"), ("touches", "cKey"), ("commandes", "cFn"), ("lettres", "cText"), ("entree", "cEnter"),
		("accent", "cHot")
	]
	/// Those a theme needs; the others are derived when it does not name them.
	private static let needed = ["cBack", "cKey", "cHot"]
	/// What else makes the look: a choice, then a number.
	private static let choices = [
		("style", "look"), ("habit", "style"), ("forme", "keyShape"), ("bordure", "edge"), ("police", "font"), ("etoile", "starStyle"),
		("mouvement", "keyMotion")
	]
	private static let numbers = [("arrondi", "round"), ("espace", "space"), ("lignes", "lines"), ("trait", "edgeWidth")]

	/// The settings it asks for.
	fileprivate let values: [String: SettingsCatalog.Value]

	/// The theme these settings show, with the look of the keys the user chose.
	public static func write(_ settings: Settings, isDark: Bool) -> String {
		let palette = Palette(settings, isDark: isDark, needsStrongEdge: false)
		var worn = ["cBack": palette.back, "cTop": palette.top, "cKey": palette.key, "cFn": palette.special, "cText": palette.ink]
		worn["cHot"] = palette.accent
		// Enter has a color of the user's own, or one made from the others, which the reader makes again.
		if settings.theme(isDark: isDark) == Palette.Theme.custom.rawValue { worn["cEnter"] = Palette.Own(settings.text).enter }
		var parts = colors.compactMap { name, id in worn[id].map { "\(name)=\($0.hex.dropFirst())" } }
		parts += choices.filter { settings.isChosen($0.1) }.map { "\($0.0)=\(settings.text($0.1))" }
		parts += numbers.filter { settings.isChosen($0.1) }.map { "\($0.0)=\(settings.number($0.1))" }
		return begins + parts.joined(separator: " ")
	}

	/// Reads a text; nil when it holds no whole theme. A name of a later version is skipped, and so is a value this one
	/// does not have: the colors alone already make the theme.
	public init?(_ text: String, _ settings: Settings) {
		guard text.utf16.count <= ThemeText.longest, let start = text.range(of: ThemeText.begins) else { return nil }
		var said: [String: String] = [:]
		for part in text[start.upperBound...].split(whereSeparator: \.isWhitespace) {
			// The words of the message around it.
			guard let equals = part.firstIndex(of: "="), equals > part.startIndex else { break }
			said[String(part[..<equals])] = String(part[part.index(after: equals)...])
		}
		var values: [String: SettingsCatalog.Value] = [:]
		for (name, id) in ThemeText.colors {
			guard let hex = said[name], hex.count == ThemeText.digits, hex.allSatisfy(\.isHexDigit) else { continue }
			values[id] = .text("#" + hex.lowercased())
		}
		if ThemeText.needed.contains(where: { values[$0] == nil }) { return nil }
		for (name, id) in ThemeText.choices { values[id] = said[name].map { .text($0) } }
		for (name, id) in ThemeText.numbers {
			guard let number = said[name], number.count <= ThemeText.longestNumber, number.allSatisfy(\.isNumber) else { continue }
			values[id] = Int(number).map { .number($0) }
		}
		self.values = values.filter { settings.accepts($0.value, for: $0.key) }
	}

	/// Wears it: a color it does not say goes back to what is derived.
	public func wear(_ settings: inout Settings) {
		settings["theme"] = .text(Palette.Theme.custom.rawValue)
		for id in ["themeNight", "ownScene"] { settings.restore(id) }
		for (_, id) in ThemeText.colors { settings.restore(id) }
		for (id, value) in values { settings[id] = value }
	}
}
