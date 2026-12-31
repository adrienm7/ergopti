// apps/ergoptia/src/ios/src/core/Selection.swift

import Foundation

/// What the bar offers for a selected text: another case, guillemets, single spaces, no accents.
enum Selection {
	/// How each change is called, and the longest text that is changed (typing.json).
	struct Texts: Decodable, Sendable {
		let longest: Int
		let small, titled, capitals, quoted, unquoted, spaces, accents: String
	}

	/// What shows in the bar, and the text that it writes.
	typealias Change = (label: String, text: String)

	private static let blanks: Set<Unicode.Scalar> = [" ", "\t"]
	private static let marks: ClosedRange<Unicode.Scalar> = "\u{0300}"..."\u{036F}"
	private static let joined: [Unicode.Scalar: String] = ["œ": "oe", "Œ": "OE", "æ": "ae", "Æ": "AE"]

	/// The changes of a text, only those that change something.
	static func changes(_ text: String, _ texts: Texts) -> [Change] {
		guard text.utf16.count <= texts.longest, text.unicodeScalars.contains(where: { !$0.isWhitespace }) else { return [] }
		let (cased, quoted) = (Casing.next(text), quoted(text))
		let shape = cased.isSame(as: Casing.small(text)) ? texts.small : cased.isSame(as: Casing.capitals(text)) ? texts.capitals : texts.titled
		let isShorter = quoted.utf16.count < text.utf16.count
		let all = [
			(shape, cased), (isShorter ? texts.unquoted : texts.quoted, quoted), (texts.spaces, tidy(text)), (texts.accents, bare(text))
		]
		return all.filter { !$0.1.isSame(as: text) }
	}

	private static func trimmed(_ text: String.UnicodeScalarView.SubSequence) -> String.UnicodeScalarView.SubSequence {
		guard let start = text.firstIndex(where: { !$0.isWhitespace }), let end = text.lastIndex(where: { !$0.isWhitespace }) else {
			return text.prefix(0)
		}
		return text[start...end]
	}

	/// Puts a text between guillemets, or takes them away.
	static func quoted(_ text: String) -> String {
		let scalars = text.unicodeScalars
		let inside = trimmed(Substring(text).unicodeScalars)
		if inside.count > 1, inside.first == "«", inside.last == "»" { return String(trimmed(inside.dropFirst().dropLast())) }
		return String(scalars[..<inside.startIndex]) + "«\u{00A0}" + String(inside) + "\u{00A0}»" + String(scalars[inside.endIndex...])
	}

	/// The same letters without their accents, casing kept.
	static func bare(_ text: String) -> String {
		var out = String.UnicodeScalarView()
		for scalar in text.decomposedStringWithCanonicalMapping.unicodeScalars where !marks.contains(scalar) {
			out.append(contentsOf: (joined[scalar] ?? String(scalar)).unicodeScalars)
		}
		return String(out).precomposedStringWithCanonicalMapping
	}

	/// One space between words, none at the ends of the lines.
	static func tidy(_ text: String) -> String {
		text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
			let words = line.unicodeScalars.split(whereSeparator: blanks.contains)
			// A tab alone between two words was put there on purpose.
			var out = String.UnicodeScalarView()
			for (i, word) in words.enumerated() {
				if i > 0 {
					let gap = line.unicodeScalars[words[i - 1].endIndex..<word.startIndex]
					out.append(gap.count == 1 ? gap.first! : " ")
				}
				out.append(contentsOf: word)
			}
			return String(out)
		}.joined(separator: "\n")
	}
}
