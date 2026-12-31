// apps/ergoptia/src/ios/src/core/ForWidgets.swift

import Foundation

// What the app and the keyboard prepare for the widgets, from what these do not read.

extension Worn {
	/// - Parameters:
	///   - layout: A layout by its identifier, nil for one that is gone.
	///   - families: Those of the hotstrings.
	///   - catalog: That of the widgets.
	public init(
		_ settings: Settings, layout: (String) -> Layout?, families: [SettingsCatalog.Family], catalog: WidgetCatalog
	) {
		func tones(_ palette: Palette) -> ThemeTones {
			ThemeTones(top: palette.top, back: palette.back, key: palette.key, ink: palette.ink, accent: palette.accent)
		}
		func palette(_ settings: Settings, _ theme: String, isDark: Bool = false) -> Palette {
			Palette(settings, wearing: theme, isDark: isDark, needsStrongEdge: false)
		}
		// A touch on a theme brings its own accent (`Settings.wear`).
		var plain = settings
		plain.restore(Touched.Name.accent)
		let used = [settings.layout] + settings.recentLayouts.filter { $0 != settings.layout }
		let layouts = used.compactMap(layout).prefix(catalog.limits.layouts)
		guard let typed = layouts.first else { preconditionFailure("no layout to show") }
		let on = Set(families.filter(settings.isOn).map(\.id))
		self.init(
			typed: typed.id, layouts: layouts.map { Picture($0, catalog) }.sorted { ($0.name, $0.id) < ($1.name, $1.id) },
			day: tones(palette(settings, settings.theme(isDark: false))), night: tones(palette(settings, settings.theme(isDark: true), isDark: true)),
			hasNight: settings.theme(isDark: true) != settings.theme(isDark: false), light: tones(palette(plain, "light")),
			dark: tones(palette(plain, "dark", isDark: true)),
			themes: catalog.themes.map { id in
				let palette = palette(plain, id)
				return Theme(id: id, tones: tones(palette), ink: palette.inkOnBack.rounded)
			},
			theme: settings.text(Touched.Name.theme), hotstrings: catalog.hotstrings.filter { on.contains($0.family) })
	}
}

extension Worn.Picture {
	fileprivate init(_ layout: Layout, _ catalog: WidgetCatalog) {
		let codes = catalog.keyRows.all.joined().filter(layout.has)
		let direct = Set(layout.rows.keys.compactMap { layout.value($0, []) })
		self.init(
			id: layout.id, name: layout.name,
			keys: Dictionary(uniqueKeysWithValues: codes.map { code in
				(code, [Layout.Level(), .shift, .altgr].map { level in
					let text = layout.drawn(layout.value(code, level))
					// The letters stand on keys as capitals, as on a keyboard.
					return level.isEmpty && text.count == 1 ? Casing.upper(text) : text
				})
			}),
			letters: Set(codes.filter(layout.isWanted)),
			// A board of big keys has its own ways to write: nothing is left out there.
			words: catalog.practice.filter { layout.big != nil || $0.allSatisfy { direct.contains(String($0)) } })
	}
}

extension Given.Clip {
	/// What a widget may show of the copies: the pinned ones, by the name the user gave or by their beginning; never a
	/// picture, nor one its application marked as private.
	/// - Parameter most: How much of its beginning.
	public static func all(_ clips: [Clips.Clip], most: Int) -> [Given.Clip] {
		clips.compactMap { clip in
			let line = clip.text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
			guard clip.isPinned, clip.isSensitive != true, let line else { return nil }
			return Given.Clip(name: clip.name ?? String(line.prefix(most)), text: clip.text)
		}
	}
}
