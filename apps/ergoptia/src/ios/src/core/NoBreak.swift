// apps/ergoptia/src/ios/src/core/NoBreak.swift

import Foundation

/// The spaces at which no line breaks, written where the user asked for them: before a unit, and beside the signs of French.
enum NoBreak {
	private static let quotes: (opening: Unicode.Scalar, closing: Unicode.Scalar) = ("«", "»")

	/// What to write instead of the end of the line when a key ends a unit after its number, « 5 km »; or nil.
	static func unit(_ line: String, _ key: Unicode.Scalar, among units: [String]) -> String? {
		let typed = Array(line.unicodeScalars)
		for unit in units.map({ Array($0.unicodeScalars) }) {
			// A sign is a unit at once, letters only when their word ends: « 5 m » may still be « 5 maisons ».
			let isSign = unit.last?.isLetterOrDigit == false
			if !isSign, key.isLetterOrDigit || key == "/" { continue }
			let text = isSign ? typed + [key] : typed
			let space = text.count - unit.count - 1
			guard space > 0, text.suffix(unit.count).elementsEqual(unit), text[space] == " ",
				text[space - 1].properties.generalCategory == .decimalNumber
			else { continue }
			return Wraps.noBreak + text[(space + 1)...].map(String.init).joined() + (isSign ? "" : String(key))
		}
		return nil
	}

	/// The space that French puts between a word and this sign, or between « and its word; nil for none.
	static func tie(_ line: String, _ key: Unicode.Scalar, _ spacing: AutomaticSpace.Spacing) -> String? {
		let end = Array(line.unicodeScalars.suffix(2))
		if key == " " { return spacing != .none && end.last == quotes.opening ? Wraps.noBreak : nil }
		guard AutomaticSpace.isParted(key, spacing), end.count == 2, end[1] == " ", !end[0].properties.isWhitespace else { return nil }
		return key == ":" || key == quotes.closing ? Wraps.noBreak : Wraps.narrow
	}
}
