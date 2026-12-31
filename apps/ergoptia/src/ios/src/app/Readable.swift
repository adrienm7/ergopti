// apps/ergoptia/src/ios/src/app/Readable.swift

import KeyboardCore
import SwiftUI

extension Color {
	/// For the text beside a title: the gray of iOS is under the contrast of WCAG AAA, this one is over it.
	static let beside = Color.primary.opacity(0.78)
}

/// A title, its value, and what explains them, in colors that reach WCAG AAA.
struct ValueRow: View {
	let title: String
	let value: String

	var body: some View {
		LabeledContent {
			Text(value).foregroundStyle(Color.beside)
		} label: {
			Text(title)
		}
	}
}

extension Text {
	/// The text above or under a group of rows.
	func aroundRows() -> some View { foregroundStyle(Color.beside) }
}

/// Gives the pages an accent that reads well, and the keyboard's preview when the button of the top bar asks for it.
/// A button that floated over the page hid the end of its texts and of its values.
private struct PageFrame: ViewModifier {
	@EnvironmentObject private var model: AppModel
	@Environment(\.colorScheme) private var scheme
	@State private var showsPreview = false

	func body(content: Content) -> some View {
		content
			.tint(Color(UIColor(Palette.pageAccent(isDark: scheme == .dark))))
			.toolbar {
				ToolbarItem(placement: .primaryAction) {
					Button {
						showsPreview.toggle()
					} label: {
						Image(systemName: showsPreview ? "keyboard.chevron.compact.down" : "keyboard")
					}
					.accessibilityLabel(showsPreview ? "Masquer l’aperçu du clavier" : "Voir le clavier")
					.accessibilityIdentifier("preview")
				}
			}
			.safeAreaInset(edge: .bottom, spacing: 0) {
				if showsPreview { PreviewView(settings: model.settings, mode: model.mode, screen: model.screen) }
			}
	}
}

extension View {
	/// The widest a line of a list gets: a longer one loses the eye between a name and its mark.
	private static var readableWidth: CGFloat { CGFloat(Tuning.Lists.width) }

	/// Keeps the lines of a list as wide as the eye reads well, on a wide screen too.
	func readable() -> some View {
		frame(maxWidth: Self.readableWidth).frame(maxWidth: .infinity).background(Color(uiColor: .systemGroupedBackground))
	}

	/// A page of the app: its accent, and the button that shows the keyboard.
	func pageFrame() -> some View { modifier(PageFrame()) }
}
