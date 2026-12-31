// apps/ergoptia/src/ios/src/core/NoBreak.swift

import Foundation

/// The space at which no line breaks, written before a unit where the user asked for it.
enum NoBreak {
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
}
