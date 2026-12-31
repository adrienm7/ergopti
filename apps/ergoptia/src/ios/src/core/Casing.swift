// apps/ergoptia/src/ios/src/core/Casing.swift

/// Changes of case. `lower`, `upper` and `title` never change the length of a text, so that a position before the change
/// is the same after it: the rule of the hotstring engines. `next` is what Shift does, with the complete rules of Unicode.
enum Casing {
	/// What separates a letter of ASCII from its capital.
	private static let step = UInt8(ascii: "a") ^ UInt8(ascii: "A")

	/// - Parameter plain: The letters of ASCII that change, which need no table: the triggers of the hotstrings hold little else.
	private static func map(_ text: String, plain: ClosedRange<UInt8>, _ change: (Unicode.Scalar.Properties) -> String) -> String {
		var out = String.UnicodeScalarView()
		for scalar in text.unicodeScalars {
			if scalar.isASCII {
				let letter = UInt8(scalar.value)
				out.append(plain.contains(letter) ? Unicode.Scalar(letter ^ step) : scalar)
				continue
			}
			let changed = change(scalar.properties)
			let isSameLength = changed.utf16.count == UTF16.width(scalar)
			if isSameLength { out.append(contentsOf: changed.unicodeScalars) } else { out.append(scalar) }
		}
		return String(out)
	}

	static func lower(_ text: String) -> String { map(text, plain: UInt8(ascii: "A")...UInt8(ascii: "Z"), \.lowercaseMapping) }

	static func upper(_ text: String) -> String { map(text, plain: UInt8(ascii: "a")...UInt8(ascii: "z"), \.uppercaseMapping) }

	/// The first letter as a capital, the rest as it is.
	static func title(_ text: String) -> String {
		guard let first = text.unicodeScalars.first else { return text }
		return upper(String(first)) + String(text.unicodeScalars.dropFirst())
	}

	/// Capitals with the complete rules of Unicode: « straße » gives « STRASSE ».
	static func capitals(_ text: String) -> String {
		text.unicodeScalars.map(\.properties.uppercaseMapping).joined()
	}

	private static let sigma: Unicode.Scalar = "Σ"
	private static let lastSigma = "ς"

	/// Small letters with the complete rules of Unicode: the sigma that ends a word is « ς ».
	static func small(_ text: String) -> String {
		let scalars = Array(text.unicodeScalars)
		return scalars.indices.map { place in
			let isLast = scalars[place] == sigma && isCased(scalars[..<place].reversed()) && !isCased(scalars[(place + 1)...])
			return isLast ? lastSigma : scalars[place].properties.lowercaseMapping
		}.joined()
	}

	/// Whether the first of these that counts is a letter with a case: marks and apostrophes stand between two letters.
	private static func isCased(_ scalars: some Sequence<Unicode.Scalar>) -> Bool {
		scalars.first { !$0.properties.isCaseIgnorable }?.properties.isCased ?? false
	}

	/// A capital to each word, small letters after it. A word begins the text and follows a space or a dash; the signs before
	/// it leave it its capital, and an apostrophe inside it begins no other: « d’abord » has one capital, « jean-pierre » two.
	static func titled(_ text: String) -> String {
		var titled = ""
		var waits = true
		for scalar in small(text).unicodeScalars {
			let opens = scalar.isWhitespace || scalar.properties.generalCategory == .dashPunctuation
			let isCapital = waits && !opens && !scalar.isPunctuation
			titled += isCapital ? scalar.properties.titlecaseMapping : String(scalar)
			waits = opens || (waits && !isCapital)
		}
		return titled
	}

	/// The next case of a text: small letters, then a capital to each word, then capitals alone, and small again.
	static func next(_ text: String) -> String { change(for: text)(text) }

	/// The change that gives a text its next case. Applied to what stands before the cursor, it tells where the cursor goes:
	/// the text may get longer.
	static func change(for text: String) -> (String) -> String {
		let title = titled(text)
		if text.isSame(as: small(text)) { return titled }
		if text.isSame(as: title), !title.isSame(as: capitals(text)) { return capitals }
		return small
	}
}

extension Unicode.Scalar {
	var isLetter: Bool {
		switch properties.generalCategory {
		case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: return true
		default: return false
		}
	}

	var isPunctuation: Bool {
		switch properties.generalCategory {
		case .connectorPunctuation, .openPunctuation, .closePunctuation, .initialPunctuation, .finalPunctuation, .otherPunctuation:
			return true
		default: return false
		}
	}

	var isDigit: Bool { properties.generalCategory == .decimalNumber }
	var isLetterOrDigit: Bool { isLetter || isDigit }
	var isWhitespace: Bool { properties.isWhitespace }
	/// A space no line may break at: it stands inside a text, unlike the others.
	var isNoBreak: Bool { self == "\u{00A0}" || self == "\u{202F}" }
}
