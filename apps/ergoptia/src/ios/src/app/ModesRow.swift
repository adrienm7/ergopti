// apps/ergoptia/src/ios/src/app/ModesRow.swift

import KeyboardCore
import SwiftUI

/// The modes of the keyboard for the screen this page sizes, each with its picture, and the keyboard as the one chosen
/// makes it.
struct ModesRow: View {
	/// The least width of a tile, for its picture and its name.
	private static let least = CGFloat(ModeData.Drawn.tileLeast)
	private static let gap = CGFloat(ModeData.Drawn.gap)

	let title: String
	@EnvironmentObject private var model: AppModel

	private var posture: Posture { model.mode.posture(isUnfolded: model.screen.isUnfolded) }
	private var stand: Stand { Stand(model.settings, posture) }

	var body: some View {
		let stand = self.stand
		VStack(alignment: .leading, spacing: ModesRow.gap) {
			Text(title).font(.headline).accessibilityAddTraits(.isHeader)
			Text(posture.help).foregroundStyle(Color.beside)
			LazyVGrid(columns: [GridItem(.adaptive(minimum: ModesRow.least), spacing: ModesRow.gap)], spacing: ModesRow.gap) {
				ForEach(KeyboardMode.allCases, id: \.self) { mode in tile(mode, isChosen: mode == stand.mode) }
			}
			// The hands of the pictures are those of the screen, whatever the direction of the language.
			.environment(\.layoutDirection, .leftToRight)
			PreviewView(settings: model.settings, mode: model.mode, screen: model.screen)
			Text(ModeData.Texts.noFloat).foregroundStyle(Color.beside)
		}
		if model.settings.isChosen(stand.modeId) {
			Button(ModeData.Texts.reset) {
				model.settings.restore(stand.modeId)
				follow()
			}
			.accessibilityIdentifier("mode-reset")
		}
	}

	private func tile(_ mode: KeyboardMode, isChosen: Bool) -> some View {
		Button {
			model.settings[stand.modeId] = .text(mode.rawValue)
			follow()
		} label: {
			VStack {
				Image(uiImage: ModePicture.image(mode, isWide: posture.isWide))
				Text(mode.name).lineLimit(2).multilineTextAlignment(.center)
			}
			.frame(maxWidth: .infinity, minHeight: ModesRow.least)
			.foregroundStyle(isChosen ? Color.accentColor : Color.primary)
			.overlay {
				RoundedRectangle(cornerRadius: ModesRow.gap).strokeBorder(isChosen ? Color.accentColor : Color.beside, lineWidth: isChosen ? 3 : 1)
			}
			.contentShape(Rectangle())
		}
		// In a list, a plain button takes its own touches, not those of the whole row.
		.buttonStyle(.plain)
		.accessibilityAddTraits(isChosen ? .isSelected : [])
		.accessibilityIdentifier("mode-\(mode.rawValue)")
	}

	/// The sizes of the page are those of what the keyboard now shows.
	private func follow() {
		guard model.mode.isWide else { return }
		let mode = KeyboardMode(model.settings, posture)
		if mode.isAcross { model.mode = mode == .thumbs ? .split : .whole }
	}
}
