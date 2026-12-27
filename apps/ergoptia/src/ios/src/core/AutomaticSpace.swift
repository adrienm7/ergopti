// apps/ergoptia/src/ios/src/core/AutomaticSpace.swift

/// The space written by itself after a hotstring of the magic key and after a suggestion: when it is, and what the next
/// key does with it. The text alone decides, as on every other system, which replays automatic_space_vectors.json.
enum AutomaticSpace {
	private static let noBreaks = Set("\u{00A0}\u{202F}".unicodeScalars)
	/// What opens, joins or leads an address: the word goes on. No-break spaces are spaces that are there.
	private static let goesOn = Set("([{«“‘¿¡'’-\u{2010}\u{2011}/\\@#_=".unicodeScalars).union(noBreaks)
	/// The signs that stick to the word before them.
	private static let sticks = Set(".,…)]}”’'-\u{2010}\u{2011}/".unicodeScalars)
	/// Those before which French leaves a space.
	private static let french = Set("!?;:»".unicodeScalars)

	/// - Parameters:
	///   - before: The line up to the cursor, with what was just written.
	///   - after: What follows the cursor.
	static func isWanted(before: String, after: String) -> Bool {
		guard let last = before.unicodeScalars.last, !last.isWhitespace, !goesOn.contains(last) else { return false }
		guard let next = after.unicodeScalars.first, next != "\n" else { return true }
		return !next.isWhitespace && !sticks.contains(next) && !french.contains(next) && !noBreaks.contains(next)
	}

	/// Whether the key typed right after our space takes its place.
	static func isTaken(by key: String, before: String, inFrench: Bool) -> Bool {
		guard let sign = key.unicodeScalars.first, key.unicodeScalars.count == 1 else { return false }
		// A straight quote closes one opened on the line, else it opens a new one.
		if sign == "\"" { return !before.unicodeScalars.filter { $0 == "\"" }.count.isMultiple(of: 2) }
		return sticks.contains(sign) || noBreaks.contains(sign) || (!inFrench && french.contains(sign))
	}
}
