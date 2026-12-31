// apps/ergoptia/src/ios/src/app/ThemeCreation.swift

import KeyboardCore
import PhotosUI
import SwiftUI

/// The rows that make a theme: from a color, from a photo, or from the theme worn.
struct ThemeCreation: View {
	@EnvironmentObject private var model: AppModel
	@Environment(\.colorScheme) private var scheme
	@State private var photo: PhotosPickerItem?
	/// The color each row begins with: the accent worn is another one as soon as a theme is made.
	@State private var pale: Color
	@State private var deep: Color

	init(_ settings: Settings) {
		let accent = Color(UIColor(Palette(settings, isDark: false, needsStrongEdge: false).accent))
		(_pale, _deep) = (State(initialValue: accent), State(initialValue: accent))
	}

	var body: some View {
		color(Texts.Themes.pale, Texts.Themes.paleHint, $pale, isDeep: false).accessibilityIdentifier("theme-pale")
		color(Texts.Themes.deep, Texts.Themes.deepHint, $deep, isDeep: true).accessibilityIdentifier("theme-deep")
		PhotosPicker(selection: $photo, matching: .images) { described(Texts.Themes.photo, Texts.Themes.photoHint) }
			.accessibilityIdentifier("theme-photo")
			.onChange(of: photo) { item in
				guard let item else { return }
				Task { await take(item) }
			}
		if model.settings.text("theme") != "custom" {
			Button {
				model.settings.ownTheme(isDark: scheme == .dark)
			} label: {
				described(Texts.Themes.change, Texts.Themes.changeHint)
			}
			.accessibilityIdentifier("theme-change")
		}
	}

	/// The theme follows the color while it is looked for.
	private func color(_ title: String, _ help: String, _ chosen: Binding<Color>, isDeep: Bool) -> some View {
		ColorPicker(selection: chosen, supportsOpacity: false) { described(title, help) }
			.onChange(of: chosen.wrappedValue) { color in
				if let made = ThemeMaker(hex: color.hex, isDeep: isDeep) { model.settings.wear(made) }
			}
	}

	private func described(_ title: String, _ help: String) -> some View {
		VStack(alignment: .leading) {
			Text(title).foregroundStyle(Color.primary)
			Text(help).font(.footnote).foregroundStyle(Color.beside)
		}
	}

	private func take(_ item: PhotosPickerItem) async {
		defer { photo = nil }
		guard let picture = await PictureRow.take(item, model), let points = GroundView.points(picture) else { return }
		model.settings.wear(ThemeMaker(pixels: points))
	}
}
