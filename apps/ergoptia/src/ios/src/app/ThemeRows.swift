// apps/ergoptia/src/ios/src/app/ThemeRows.swift

import KeyboardCore
import SwiftUI

/// The themes made by hand, each with its name, as a key on its background.
struct ReadyThemes: View {
	let title: String
	/// A tile, and what is drawn in it.
	private enum Tile {
		static let width = CGFloat(Tuning.Themes.width)
		static let height = CGFloat(Tuning.Themes.height)
		static let gap = CGFloat(Tuning.Themes.gap)
		static let key = CGSize(width: 36, height: 32)
		static let accent = CGFloat(Tuning.Themes.accent)
		static let ring = CGFloat(Tuning.Themes.ring)
		static let line = CGFloat(Tuning.Themes.line)
	}

	@EnvironmentObject private var model: AppModel

	var body: some View {
		VStack(alignment: .leading, spacing: Tile.gap * 2) {
			Text(title)
			ForEach(model.catalog.themeGroups) { group in
				VStack(alignment: .leading, spacing: Tile.gap) {
					Text(group.name).font(.headline).accessibilityAddTraits(.isHeader)
					LazyVGrid(columns: [GridItem(.adaptive(minimum: Tile.width), spacing: Tile.gap, alignment: .top)], alignment: .leading, spacing: Tile.gap) {
						ForEach(model.catalog.readyThemes.filter { $0.group == group.id }) { theme in tile(theme) }
					}
				}
			}
		}
		.buttonStyle(.borderless)
	}

	private func tile(_ theme: Palette.Ready) -> some View {
		let palette = Palette(model.settings, wearing: theme.id, isDark: false, needsStrongEdge: false)
		func color(_ tone: Tone) -> Color { Color(UIColor(tone)) }
		let isWorn = model.settings.text("theme") == theme.id
		return Button {
			model.settings.wear(theme)
		} label: {
			VStack {
				ZStack {
					RoundedRectangle(cornerRadius: Tile.gap)
						.fill(LinearGradient(colors: [color(palette.top), color(palette.back)], startPoint: .top, endPoint: .bottom))
					HStack {
						Text("a").foregroundStyle(color(palette.ink)).frame(width: Tile.key.width, height: Tile.key.height)
							.background(color(palette.key), in: RoundedRectangle(cornerRadius: Tile.gap))
						Circle().fill(color(palette.accent)).frame(width: Tile.accent, height: Tile.accent)
					}
				}
				.frame(height: Tile.height)
				// A white theme has no other edge on a white page.
				.overlay {
					RoundedRectangle(cornerRadius: Tile.gap)
						.strokeBorder(isWorn ? Color.accentColor : Color.beside, lineWidth: isWorn ? Tile.ring : Tile.line)
				}
				.accessibilityHidden(true)
				Text(theme.name).font(.footnote).foregroundStyle(Color.primary).multilineTextAlignment(.center)
			}
		}
		.accessibilityLabel(theme.name).accessibilityAddTraits(isWorn ? .isSelected : []).accessibilityIdentifier("theme-\(theme.id)")
	}
}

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
			notice = "Thème copié"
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
