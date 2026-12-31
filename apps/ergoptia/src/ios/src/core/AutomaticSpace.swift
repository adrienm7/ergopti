// apps/ergoptia/src/ios/src/core/AutomaticSpace.swift

import Foundation

/// The space the keyboard writes by itself after a hotstring or a word of the bar: when there is one, and which key takes
/// it back. The computers follow the same characters (magic_key_space.json) and the same cases.
public struct AutomaticSpace: Decodable, Sendable {
	/// Characters a list of the file holds one after the other.
	private struct Signs: Decodable, Sendable {
		let all: Set<Unicode.Scalar>

		init(from decoder: Decoder) throws {
			all = Set(try decoder.singleValueContainer().decode(String.self).unicodeScalars)
			if all.isEmpty {
				throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "no character"))
			}
		}

		func has(_ scalar: Unicode.Scalar) -> Bool { all.contains(scalar) }
	}

	private enum CodingKeys: String, CodingKey {
		case blanks, sticks, quote
		case goesOn = "word_goes_on"
		case noBreak = "no_break"
		case spacedSigns = "spaced_signs"
	}

	/// How a text parts its signs from the words before them.
	enum Spacing {
		/// No sign has a space before it.
		case none
		/// « Oui ! », as in France.
		case french
		/// « Oui! », but « Oui : », as in Canada.
		case canadian
	}

	private let blanks, goesOn, sticks, noBreak, spacedSigns, quote: Signs
	private static let newLine: Unicode.Scalar = "\n"
	/// The signs before which French leaves a space, then those before which Canada does.
	private static let (french, canadian) = (Set("!?;:»".unicodeScalars), Set(":»".unicodeScalars))
	/// The signs that are the eyes of a face, and those that end it.
	private static let (eyes, faces) = (Set(":;".unicodeScalars), Set(")(-DP".unicodeScalars))

	public init(json: Data) throws { self = try JSONDecoder().decode(AutomaticSpace.self, from: json) }

	/// Whether a space follows what was just written.
	/// - Parameters:
	///   - line: The line before the cursor, what was written being its end.
	///   - after: The text after the cursor, which may have its own space or sign.
	func follows(_ line: String, before after: String) -> Bool {
		guard let last = line.unicodeScalars.last, !blanks.has(last), !goesOn.has(last) else { return false }
		guard let next = after.unicodeScalars.first, next != AutomaticSpace.newLine else { return true }
		return !blanks.has(next) && !spacedSigns.has(next) && !isTakenBack(by: next, line, spacing: .french)
	}

	/// Whether the next key takes the space back: it sticks to the word, ends the line, or brings a space of its own.
	/// - Parameters:
	///   - line: The line up to the space.
	///   - spacing: How the language of the text parts its signs from the words.
	func isTakenBack(by key: Unicode.Scalar, _ line: String, spacing: Spacing) -> Bool {
		if quote.has(key) { return !line.unicodeScalars.filter(quote.has).count.isMultiple(of: 2) }
		if key == AutomaticSpace.newLine || sticks.has(key) || noBreak.has(key) { return true }
		return spacedSigns.has(key) && !AutomaticSpace.isParted(key, spacing)
	}

	/// Whether a language puts a space between a word and this sign.
	static func isParted(_ key: Unicode.Scalar, _ spacing: Spacing) -> Bool {
		switch spacing {
		case .none: return false
		case .french: return french.contains(key)
		case .canadian: return canadian.contains(key)
		}
	}

	/// Whether a sign that took the space may turn out to be the eyes of a face.
	func isEyes(_ key: Unicode.Scalar) -> Bool { AutomaticSpace.eyes.contains(key) }

	/// Whether this key makes a face of the eyes before it.
	func endsFace(_ key: Unicode.Scalar) -> Bool { AutomaticSpace.faces.contains(key) }
}
