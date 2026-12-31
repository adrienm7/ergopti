// apps/ergoptia/src/ios/src/app/ThemeRows.swift

import KeyboardCore
import SwiftUI

/// Copies the theme, sends it, or wears one that was copied.
struct ShareTheme: View {
	@EnvironmentObject private var model: AppModel
	@Environment(\.colorScheme) private var scheme
	/// What the last button did.
	@State private var notice: String?

	private var text: String { ThemeText.write(model.settings, isDark: scheme == .dark) }

	var body: some View {
		Button {
			UIPasteboard.general.string = text
			notice = Texts.Themes.copied
		} label: {
			described(Texts.Themes.copy, Texts.Themes.copyHint)
		}
		.accessibilityIdentifier("theme-copy")
		ShareLink(Texts.Themes.send, item: text)
		Button {
			guard let theme = ThemeText(UIPasteboard.general.string ?? "", model.settings) else {
				notice = Texts.Themes.none
				return
			}
			theme.wear(&model.settings)
			notice = nil
		} label: {
			described(Texts.Themes.paste, Texts.Themes.pasteHint)
		}
		.accessibilityIdentifier("theme-paste")
		if let notice { Text(notice).foregroundStyle(Color.beside) }
	}

	private func described(_ title: String, _ help: String) -> some View {
		VStack(alignment: .leading) {
			Text(title)
			Text(help).font(.footnote).foregroundStyle(Color.beside)
		}
	}
}

/// The theme Android draws from the wallpaper, in gray: a touch says why this system has none.
struct WallpaperTheme: View {
	@State private var asks = false

	var body: some View {
		Button {
			asks = true
		} label: {
			Text(Texts.Themes.wallpaperOff).foregroundStyle(Color.beside)
		}
		.accessibilityIdentifier("theme-wallpaper")
		.alert(Texts.Themes.wallpaperWhy, isPresented: $asks) { Button("OK", role: .cancel) {} }
	}
}
