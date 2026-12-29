// apps/ergoptia/src/ios/src/app/ColorRows.swift

import KeyboardCore
import SwiftUI

extension Color {
	/// A color of the shared data or of a setting, « #6cb6ff »; nil for an empty text.
	init?(hex: String) {
		guard let tone = Tone(hex: String(hex.dropFirst())) else { return nil }
		self.init(UIColor(tone))
	}

	/// The color as a setting holds it: opaque and in sRGB, as the keyboard draws it.
	var hex: String {
		var (red, green, blue): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
		UIColor(self).getRed(&red, green: &green, blue: &blue, alpha: nil)
		func part(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
		return String(format: "#%02x%02x%02x", part(red), part(green), part(blue))
	}
}

/// One color of the user's own, and how to leave it to the theme again.
struct ColorRow: View {
	let row: SettingsCatalog.Row
	@EnvironmentObject private var model: AppModel
	@Environment(\.colorScheme) private var scheme

	/// The color in force, which the theme gives until the user picks one.
	private var current: Color {
		if let own = Color(hex: model.settings.text(row.id)) { return own }
		let palette = Palette(model.settings, isDark: scheme == .dark, needsStrongEdge: false)
		let tones = [
			"cHot": palette.accent, "cBack": palette.back, "cTop": palette.top, "cKey": palette.key, "cFn": palette.special, "cText": palette.ink
		]
		return Color(UIColor(tones[row.id] ?? palette.dress(.enter).fill))
	}

	var body: some View {
		ColorPicker(
			row.label, selection: .init(get: { current }, set: { model.settings[row.id] = .text($0.hex) }), supportsOpacity: false)
		if model.settings.isChosen(row.id) { Button("Laisser au thème") { model.settings.restore(row.id) } }
	}
}

/// What is common to the grids of colors: the least size Apple asks for a target.
private enum Swatch {
	static let side: CGFloat = 44
	static let ring: CGFloat = 4
	static var columns: [GridItem] { [GridItem(.adaptive(minimum: side + ring), spacing: ring * 2)] }
}

/// The accents to try, each called by its name.
struct AccentGrid: View {
	let title: String
	@EnvironmentObject private var model: AppModel

	var body: some View {
		VStack(alignment: .leading) {
			Text(title)
			LazyVGrid(columns: Swatch.columns, spacing: Swatch.ring * 2) {
				ForEach(model.catalog.accents, id: \.self) { accent in
					let isChosen = model.settings.text("cHot") == accent.color
					Button {
						model.settings["cHot"] = .text(accent.color)
					} label: {
						Circle().fill(Color(hex: accent.color) ?? .clear).frame(width: Swatch.side, height: Swatch.side)
							.overlay { if isChosen { Image(systemName: "checkmark").foregroundStyle(Color.black).bold() } }
					}
					.accessibilityLabel(accent.name).accessibilityAddTraits(isChosen ? .isSelected : [])
				}
			}
			// Each color takes its own tap, not the whole row.
			.buttonStyle(.borderless)
		}
	}
}

/// The sets of colors that go together, as a key of each.
struct SetGrid: View {
	let title: String
	@EnvironmentObject private var model: AppModel

	var body: some View {
		VStack(alignment: .leading) {
			Text(title)
			LazyVGrid(columns: Swatch.columns, spacing: Swatch.ring * 2) {
				ForEach(Array(model.catalog.sets.enumerated()), id: \.offset) { i, set in
					Button {
						model.settings.take(set)
					} label: {
						RoundedRectangle(cornerRadius: Swatch.ring * 2).fill(Color(hex: set.key) ?? .clear)
							.frame(width: Swatch.side, height: Swatch.side)
							.overlay {
								RoundedRectangle(cornerRadius: Swatch.ring * 2).strokeBorder(Color(hex: set.accent) ?? .clear, lineWidth: Swatch.ring)
							}
							.padding(Swatch.ring).background(Color(hex: set.back) ?? .clear, in: RoundedRectangle(cornerRadius: Swatch.ring * 3))
					}
					.accessibilityLabel("Palette \(i + 1)")
				}
			}
			.buttonStyle(.borderless)
		}
	}
}
