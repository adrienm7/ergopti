// apps/ergoptia/src/ios/src/core/Casing.swift

/// Changes of case that never change the length of a text, so that a position
/// before the change is the same after it. The rule of the other engines.
enum Casing {
	private static func map(_ text: String, _ change: (Unicode.Scalar.Properties) -> String) -> String {
		var out = String.UnicodeScalarView()
		for scalar in text.unicodeScalars {
			let changed = change(scalar.properties)
			let isSameLength = changed.utf16.count == UTF16.width(scalar)
			if isSameLength { out.append(contentsOf: changed.unicodeScalars) } else { out.append(scalar) }
		}
		return String(out)
	}

	static func lower(_ text: String) -> String { map(text, \.lowercaseMapping) }

	static func upper(_ text: String) -> String { map(text, \.uppercaseMapping) }

	/// The first letter as a capital, the rest as it is.
	static func title(_ text: String) -> String {
		guard let first = text.unicodeScalars.first else { return text }
		return upper(String(first)) + String(text.unicodeScalars.dropFirst())
	}

	/// The next case of a text: small letters, then a capital to each word, then capitals alone, and small again.
	static func next(_ text: String) -> String {
		let small = lower(text)
		let large = upper(text)
		var titled = ""
		var isInside = false
		for scalar in small.unicodeScalars {
			titled += isInside ? String(scalar) : upper(String(scalar))
			// « d’abord » has one capital, « jean-pierre » two.
			isInside = scalar.isLetterOrDigit || scalar == "'" || scalar == "’"
		}
		if text.isSame(as: small) { return titled }
		return text.isSame(as: titled) && !titled.isSame(as: large) ? large : small
	}
}

extension Unicode.Scalar {
	var isLetter: Bool {
		switch properties.generalCategory {
		case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: return true
		default: return false
		}
	}

	var isDigit: Bool { properties.generalCategory == .decimalNumber }
	var isLetterOrDigit: Bool { isLetter || isDigit }
	var isWhitespace: Bool { properties.isWhitespace }
	/// A space no line may break at: it stands inside a text, unlike the others.
	var isNoBreak: Bool { self == "\u{00A0}" || self == "\u{202F}" }
}
