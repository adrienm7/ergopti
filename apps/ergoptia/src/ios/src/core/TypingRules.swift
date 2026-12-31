// apps/ergoptia/src/ios/src/core/TypingRules.swift

import Foundation

/// The small rules of typing that both phones share (typing.json), whose lists are written there alone.
public struct TypingRules: Decodable, Sendable {
	/// What begins an item of a list, besides a number.
	private let listSigns: Set<String>
	/// The signs that French parts from their word by a no-break space, and those that take a narrow one.
	private let tiedSigns, narrowSigns: Set<String>
	/// What a no-break space ties to its number.
	private let units: [String]
	/// Two words that a hyphen joins.
	private let hyphened: Set<String>
	/// From how many letters, and how long apart on average, a word is spelled rather than typed.
	private struct Spelled: Decodable, Sendable {
		let letters, most: Int
		let apartMs: Double
	}

	private let spelled: Spelled
	/// The functions of a sum by their names in every language, in lower case, which the computers read too.
	let sumNames: [String: String]
	/// How the changes of a selected text are called.
	let selection: Selection.Texts
	/// What may follow the number of an item.
	private static let afterNumber: Set<Character> = [".", ")"]
	private static let slash = "/"
	private static let noBreak = "\u{00A0}"
	private static let narrow = "\u{202F}"
	private static let digits: ClosedRange<Character> = "0"..."9"

	public init(json: Data) throws { self = try JSONDecoder().decode(TypingRules.self, from: json) }

	/// Whether a new item of a list starts with a capital, as the one before does; nil when this is no new item, or the
	/// first one.
	func isItemCapital(_ before: String) -> Bool? {
		let lines = before.split(separator: "\n", omittingEmptySubsequences: false).suffix(2)
		guard lines.count == 2, let now = item(lines.last!), now.text.isEmpty, let last = item(lines.first!), last.sign == now.sign,
			let first = last.text.first, first.isLetter
		else { return nil }
		return first.isUppercase
	}

	/// What to write instead of the end of a text when a key ends a unit after its number, « 5 km »; or nil.
	func unit(_ before: String, _ key: String) -> (removed: String, text: String)? {
		// A key that writes nothing never comes here: each sign it writes is asked about in turn.
		let next = key.unicodeScalars.first!
		for unit in units {
			// A sign is a unit at once, letters only when their word ends: « 5 m » may still be « 5 maisons », or « 5 m/s ».
			let isSign = unit.unicodeScalars.last?.isLetterOrDigit == false
			if isSign ? unit != key : next.isLetterOrDigit || key == TypingRules.slash { continue }
			let removed = isSign ? " " : " " + unit
			let scalars = before.unicodeScalars
			let end = scalars.suffix(removed.unicodeScalars.count)
			guard end.elementsEqual(removed.unicodeScalars), scalars.dropLast(end.count).last?.isDigit == true else { continue }
			return (removed, TypingRules.noBreak + (isSign ? "" : unit) + key)
		}
		return nil
	}

	/// The no-break space that French puts between a word and this sign, or between « and its word; or nil.
	/// - Parameter spacing: How the text parts its signs: Canada does so before fewer of them.
	func tie(_ before: String, _ key: String, _ spacing: AutomaticSpace.Spacing) -> String? {
		if spacing == .none { return nil }
		if key == " " { return before.unicodeScalars.last == "«" ? TypingRules.noBreak : nil }
		let end = Array(before.unicodeScalars.suffix(2))
		guard end.count == 2, end[1] == " ", !end[0].isWhitespace else { return nil }
		if tiedSigns.contains(key) { return TypingRules.noBreak }
		return spacing == .french && narrowSigns.contains(key) ? TypingRules.narrow : nil
	}

	/// How many letters it takes to judge the longest word.
	var mostPaced: Int { spelled.most }

	/// Whether the last letters, whose times are given in seconds, were typed as one spells a word: each of them is meant.
	func isSpelled(_ times: [Double], letters: Int) -> Bool {
		guard letters >= spelled.letters, times.count >= letters else { return false }
		return (times.last! - times[times.count - letters]) * 1000 / Double(letters - 1) >= spelled.apartMs
	}

	/// Whether a hyphen joins two words in lower case.
	func isHyphened(_ start: String, _ end: String) -> Bool { hyphened.contains(start + " " + end) }

	/// The sign of a line that is an item, nil for a number, and its text; or nil.
	private func item(_ line: Substring) -> (sign: String?, text: Substring)? {
		let line = line.drop(while: \.isWhitespace)
		var sign: String?
		var rest = line.dropFirst()
		if let first = line.first.map(String.init), listSigns.contains(first) { sign = first } else {
			let number = line.prefix { TypingRules.digits.contains($0) }
			rest = line.dropFirst(number.count)
			guard !number.isEmpty, let end = rest.first, TypingRules.afterNumber.contains(end) else { return nil }
			rest = rest.dropFirst()
		}
		return rest.first?.isWhitespace == true ? (sign, rest.drop(while: \.isWhitespace)) : nil
	}
}
