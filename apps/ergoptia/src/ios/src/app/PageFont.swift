// apps/ergoptia/src/ios/src/app/PageFont.swift

import KeyboardCore
import SwiftUI

/// The font of the keys, for the pages of the application whose user wants it there too.
struct PageFont: Equatable {
	let id: String
	let isHeavy: Bool
	/// The room between two letters, for each unit of their size.
	let space: CGFloat

	/// Nil when the pages keep the font of iOS.
	init?(_ settings: Settings) {
		guard settings.flag("pageFont") else { return nil }
		(id, isHeavy) = (settings.text("font"), settings.flag("heavy"))
		space = CGFloat(settings.number("letterSpace")) / 100
	}

	/// This font at the size iOS gives a text of this kind, which follows what its user asked.
	@MainActor func font(_ style: UIFont.TextStyle) -> UIFont {
		let usual = UIFont.preferredFont(forTextStyle: style)
		let isBold = isHeavy || UIAccessibility.isBoldTextEnabled || style == .headline
		return KeyFonts.font(id, size: usual.pointSize, isHeavy: isBold)
	}

	/// Gives the font to the titles of the pages opened from now on.
	@MainActor static func dressTitles(_ font: PageFont?) {
		let titles = UINavigationBar.appearance()
		titles.titleTextAttributes = font.map { [.font: $0.font(.headline)] }
		titles.largeTitleTextAttributes = font.map { [.font: $0.font(.largeTitle)] }
	}
}

private struct PageFontKey: EnvironmentKey { static let defaultValue: PageFont? = nil }

extension EnvironmentValues {
	var pageFont: PageFont? {
		get { self[PageFontKey.self] }
		set { self[PageFontKey.self] = newValue }
	}
}

/// Writes a text of the pages: in the font of the user when they asked for it, in that of iOS otherwise.
private struct Written: ViewModifier {
	let style: UIFont.TextStyle
	let usual: Font
	@Environment(\.pageFont) private var font
	// Read so that the size follows iOS at once.
	@Environment(\.dynamicTypeSize) private var size

	func body(content: Content) -> some View {
		if let font {
			let written = font.font(style)
			content.font(Font(written as CTFont)).tracking(font.space * written.pointSize)
		} else {
			content.font(usual)
		}
	}
}

extension View {
	func written(_ style: UIFont.TextStyle, _ usual: Font) -> some View { modifier(Written(style: style, usual: usual)) }
	func asNote() -> some View { written(.footnote, .footnote) }
	func asCaption() -> some View { written(.caption1, .caption) }
}
