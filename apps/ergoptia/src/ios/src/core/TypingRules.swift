// apps/ergoptia/src/ios/src/core/TypingRules.swift

import Foundation

/// The small rules of typing that both phones share (typing.json), whose lists are written there alone.
public struct TypingRules: Decodable, Sendable {
	/// What begins an item of a list, besides a number.
	private let listSigns: Set<String>
	/// What may follow the number of an item.
	private static let afterNumber: Set<Character> = [".", ")"]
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
