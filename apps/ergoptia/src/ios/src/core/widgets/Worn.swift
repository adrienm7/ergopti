// apps/ergoptia/src/ios/src/core/widgets/Worn.swift

import Foundation

/// What the widgets show of the settings: the app writes it with them, and the keyboard with full access. The widgets
/// then read neither the layouts nor the themes, for which iOS gives them little memory.
public struct Worn: Codable, Equatable, Sendable {
	/// The letters of a layout, as they are drawn.
	struct Picture: Codable, Equatable, Sendable {
		let id, name: String
		/// By key: alone, with Shift, with AltGr.
		let keys: [String: [String]]
		/// The keys that write a letter.
		let letters: Set<String>
		/// The words of the exercises that its keys write alone.
		let words: [String]

		func text(_ code: String, _ layer: WidgetChoice.Layer = .base) -> String {
			keys[code]?[WidgetChoice.Layer.allCases.firstIndex(of: layer)!] ?? ""
		}

		/// The words of the exercise of a day.
		func exercise(_ day: Int, _ count: Int) -> [String] {
			words.isEmpty ? [] : (0..<min(count, words.count)).map { words[(day * count + $0) % words.count] }
		}
	}

	struct Theme: Codable, Equatable, Sendable {
		let id: String
		let tones: ThemeTones
		/// Its name on its own background.
		let ink: Tone
	}

	/// The one in use, among `layouts`.
	private var typed: String
	/// The layouts used last, in the order of their names: a tile that moved at each touch would be touched by mistake.
	let layouts: [Picture]
	/// The colors of the keyboard, by day and by night.
	private var day, night: ThemeTones
	/// Whether the night has a theme of its own.
	private let hasNight: Bool
	/// The plain colors a widget may wear whatever the theme.
	private let light, dark: ThemeTones
	/// The themes a touch may choose.
	let themes: [Theme]
	/// The one worn, which may be another.
	private(set) var theme: String
	/// The abbreviations to learn whose family is on.
	let hotstrings: [WidgetCatalog.Hotstring]

	/// How many layouts have a tile.
	static let mostLayouts = 4

	init(
		typed: String, layouts: [Picture], day: ThemeTones, night: ThemeTones, hasNight: Bool, light: ThemeTones, dark: ThemeTones, themes: [Theme],
		theme: String, hotstrings: [WidgetCatalog.Hotstring]
	) {
		(self.typed, self.layouts, self.day, self.night, self.hasNight) = (typed, layouts, day, night, hasNight)
		(self.light, self.dark, self.themes, self.theme, self.hotstrings) = (light, dark, themes, theme, hotstrings)
	}

	var layout: Picture { layouts.first { $0.id == typed }! }

	/// The words of the exercise of a day, for the page of the app that asks them.
	public func exercise(_ now: Date, catalog: WidgetCatalog) -> [String] {
		layout.exercise(DayNumber.of(Statistics.name(of: now)), catalog.limits.exerciseWords)
	}

	/// The colors a widget wears.
	func tones(_ color: WidgetChoice.Color, isDark: Bool) -> ThemeTones {
		switch color {
		case .theme: return isDark ? night : day
		case .system: return isDark ? dark : light
		case .light: return light
		case .dark: return dark
		}
	}

	/// The theme after the one worn.
	var nextTheme: String { themes[((themes.firstIndex { $0.id == theme } ?? -1) + 1) % themes.count].id }

	/// What the touch of the control that goes from a theme to the next does.
	public var next: WidgetLink { .wear(nextTheme) }

	/// The same after a touch, so that the widgets do not wait for the app; nil when it changes nothing they know.
	public func after(_ link: WidgetLink) -> Worn? {
		var worn = self
		switch link {
		case .wear(let id):
			guard let theme = themes.first(where: { $0.id == id }) else { return nil }
			(worn.theme, worn.day) = (id, theme.tones)
			if !hasNight { worn.night = theme.tones }
		case .type(let id):
			guard layouts.contains(where: { $0.id == id }) else { return nil }
			worn.typed = id
		case .open, .copy: return nil
		}
		return worn
	}
}
