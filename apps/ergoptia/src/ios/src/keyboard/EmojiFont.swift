// apps/ergoptia/src/ios/src/keyboard/EmojiFont.swift

import CoreText
import Foundation

/// What this iOS can draw: an emoji newer than it would show as a question mark, or as the pieces it joins.
struct EmojiFont {
	private static let size: CGFloat = 16
	private static let joiner: Unicode.Scalar = "\u{200D}"
	private let font = CTFontCreateWithName("AppleColorEmoji" as CFString, EmojiFont.size, nil)

	func draws(_ emoji: String) -> Bool {
		guard emoji.unicodeScalars.contains(EmojiFont.joiner) else { return emoji.unicodeScalars.allSatisfy(hasGlyph) }
		// Only a joined one needs its line laid out, which is slower: drawn whole, it is one glyph.
		let text = NSAttributedString(string: emoji, attributes: [.init(kCTFontAttributeName as String): font])
		return CTLineGetGlyphCount(CTLineCreateWithAttributedString(text)) == 1
	}

	private func hasGlyph(_ scalar: Unicode.Scalar) -> Bool {
		// The marks that choose a form or name a flag have no drawing of their own.
		if scalar.properties.isVariationSelector || scalar.properties.isDefaultIgnorableCodePoint { return true }
		let units = Array(String(scalar).utf16)
		var glyphs = [CGGlyph](repeating: 0, count: units.count)
		return CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count)
	}
}
