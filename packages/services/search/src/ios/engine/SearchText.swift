// packages/services/search/src/ios/engine/SearchText.swift

import Foundation

/// A folded word, in the units JavaScript and Java count.
typealias Units = [UInt16]

/// What the search knows of a language: its empty words, its endings and its sounds.
struct Language: Sendable {
	/// The least letters an ending leaves.
	let root: Int
	let empty: Set<Units>
	let endings: [Units]
	let sounds: [(from: Units, to: Units)]

	init(_ root: Int, _ empty: String, _ endings: String, _ sounds: String) {
		func cut(_ list: String) -> [Units] { list.split(separator: " ").map { Units($0.utf16) } }
		self.root = root
		self.empty = Set(cut(empty))
		self.endings = cut(endings)
		self.sounds = sounds.split(separator: " ").map { pair in
			let sides = pair.split(separator: "=", omittingEmptySubsequences: false)
			return (Units(sides[0].utf16), Units(sides[1].utf16))
		}
	}
}

/// Cuts a text into the words a search compares, as text.js does: the same cases hold both.
public enum SearchText {
	/// A word without case nor accents, and its place in the text.
	struct Token {
		let text: Units
		let start: Int
		let end: Int
	}

	private static let letters: [UInt16: Units] = Dictionary(
		uniqueKeysWithValues: [("œ", "oe"), ("æ", "ae"), ("ß", "ss"), ("ø", "o"), ("ł", "l"), ("đ", "d"), ("ı", "i"), ("ς", "σ")]
			.map { ($0.0.utf16.first!, Units($0.1.utf16)) })
	/// The signs of punctuation that people search for.
	private static let signs = Set("@#%&*/".unicodeScalars)
	/// Accents of Latin, Greek and Cyrillic, points of Hebrew, vowels of Arabic, and the emoji selector.
	private static let marks: [ClosedRange<UInt16>] = [
		0x300...0x36f, 0x591...0x5c7, 0x64b...0x65f, 0x670...0x670, 0xfe0f...0xfe0f
	]
	/// Kana and Han: no space stands between two words.
	private static let unspaced: [ClosedRange<UInt16>] = [0x3040...0x30ff, 0x3400...0x4dbf, 0x4e00...0x9fff, 0xf900...0xfaff]

	/// A text without case, accents nor ligatures.
	public static func fold(_ text: String) -> String { String(decoding: folded(text), as: UTF16.self) }

	static func folded(_ text: String) -> Units {
		let small = text.lowercased()
		if small.utf8.allSatisfy({ $0 < 0x80 }) { return Units(small.utf16) }
		let bare = small.decomposedStringWithCanonicalMapping.utf16.filter { unit in !marks.contains { $0.contains(unit) } }
		return String(decoding: bare, as: UTF16.self).precomposedStringWithCanonicalMapping.utf16.flatMap { letters[$0] ?? [$0] }
	}

	private static func isWord(_ scalar: Unicode.Scalar) -> Bool {
		switch scalar.properties.generalCategory {
		case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber, .letterNumber,
			.otherNumber, .nonspacingMark, .spacingMark, .enclosingMark:
			return true
		default: return false
		}
	}

	private static func isSign(_ scalar: Unicode.Scalar) -> Bool {
		switch scalar.properties.generalCategory {
		case .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol: return true
		default: return signs.contains(scalar)
		}
	}

	static func split(_ text: String) -> [Token] {
		let units = Units(text.utf16)
		var tokens: [Token] = []
		var at = 0
		/// Where the run of letters being read began.
		var start: Int?
		for scalar in text.unicodeScalars {
			let next = at + UTF16.width(scalar)
			if isWord(scalar) {
				start = start ?? at
			} else {
				if let begun = start { addRun(&tokens, units, begun, at) }
				start = nil
				if isSign(scalar) { add(&tokens, units, at, next) }
			}
			at = next
		}
		if let begun = start { addRun(&tokens, units, begun, at) }
		return tokens
	}

	private static func add(_ tokens: inout [Token], _ units: Units, _ start: Int, _ end: Int) {
		let text = folded(String(decoding: units[start..<end], as: UTF16.self))
		if !text.isEmpty { tokens.append(Token(text: text, start: start, end: end)) }
	}

	/// A run of letters: its parts without spaces are cut into pairs of characters.
	private static func addRun(_ tokens: inout [Token], _ units: Units, _ start: Int, _ end: Int) {
		func isUnspaced(_ at: Int) -> Bool { unspaced.contains { $0.contains(units[at]) } }
		var from = start
		while from < end {
			let pairs = isUnspaced(from)
			var to = from + 1
			while to < end, isUnspaced(to) == pairs { to += 1 }
			if !pairs {
				add(&tokens, units, from, to)
			} else if to == from + 1 {
				tokens.append(Token(text: [units[from]], start: from, end: to))
			} else {
				for at in from..<(to - 1) { tokens.append(Token(text: Units(units[at...(at + 1)]), start: at, end: at + 2)) }
			}
			from = to
		}
	}

	/// A word without its ending; a double letter left at the end becomes one.
	static func stem(_ word: Units, _ language: Language) -> Units {
		for ending in language.endings {
			let left = word.count - ending.count
			guard left >= language.root, word[left...].elementsEqual(ending) else { continue }
			let isDoubled = left > 1 && word[left - 1] == word[left - 2]
			return Units(word[..<(isDoubled ? left - 1 : left)])
		}
		return word
	}

	/// What a word sounds like, each double letter made one.
	static func sound(_ word: Units, _ language: Language) -> Units {
		var heard = word
		for (from, to) in language.sounds { heard = replace(heard, from, to) }
		var out: Units = []
		for unit in heard where unit != out.last { out.append(unit) }
		return out
	}

	private static func replace(_ word: Units, _ from: Units, _ to: Units) -> Units {
		var out: Units = []
		var at = 0
		while at < word.count {
			if word[at...].starts(with: from) {
				out += to
				at += from.count
			} else {
				out.append(word[at])
				at += 1
			}
		}
		return out
	}
}
