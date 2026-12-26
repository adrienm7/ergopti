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

/// Gives the pages an accent that reads well, and the keyboard's preview when the floating button asks for it.
private struct PageFrame: ViewModifier {
	@EnvironmentObject private var model: AppModel
	@Environment(\.colorScheme) private var scheme
	@State private var showsPreview = false
	@ScaledMetric private var side = 52.0

	func body(content: Content) -> some View {
		content
			.tint(Color(UIColor(Palette.pageAccent(isDark: scheme == .dark))))
			.safeAreaInset(edge: .bottom, spacing: 0) {
				VStack(alignment: .trailing, spacing: 0) {
					Button {
						showsPreview.toggle()
					} label: {
						Image(systemName: showsPreview ? "keyboard.chevron.compact.down" : "keyboard").font(.title2)
							.frame(width: side, height: side).background(.regularMaterial, in: Circle())
					}
					.accessibilityLabel(showsPreview ? "Masquer l’aperçu du clavier" : "Voir le clavier")
					.accessibilityIdentifier("preview")
					.padding()
					if showsPreview { PreviewView(settings: model.settings) }
				}
				.frame(maxWidth: .infinity, alignment: .trailing)
			}
	}
}

extension View {
	/// A page of the app: its accent, and the button that shows the keyboard.
	func pageFrame() -> some View { modifier(PageFrame()) }
}
