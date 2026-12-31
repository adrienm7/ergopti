// packages/features/dictionary/src/ios/engine/Letters.swift

/// A word as its UTF-16 units: every letter of charset.txt is one unit, so a
/// position in a word is a position in this array.
public typealias Units = [UInt16]

/// Data that cannot be read: the message says which and why.
public struct WordDataError: Error, CustomStringConvertible {
	public let description: String

	init(_ description: String) {
		self.description = description
	}
}

/// How a word is written: all lower case, a capital first, or all capitals.
public enum Shape {
	case lower, title, upper, mixed
}

/// The letters a word may hold, with their capital and their unaccented form
/// (charset.txt, the source every driver reads).
public final class Letters: Sendable {
	public static let apostrophe: UInt16 = 0x2019
	private static let straightApostrophe: UInt16 = 0x27
	private static let comment: UInt8 = 0x23

	private let upper: [UInt16: UInt16]
	private let lower: [UInt16: UInt16]
	/// The unaccented letters of each one, in ASCII, looked up for every letter of every word: a table by code.
	private let base: [[UInt8]]
	/// Every lower-case letter.
	public let all: Units

	/// - Parameter text: The content of charset.txt.
	public init(_ text: String) throws {
		var upper: [UInt16: UInt16] = [:]
		var lower: [UInt16: UInt16] = [:]
		var plain: [UInt16: [UInt8]] = [:]
		var all: Units = []
		for line in text.split(separator: "\n") where line.utf8.first != Letters.comment {
			let fields = line.split(separator: " ")
			guard fields.count == 3, fields[0].utf16.count == 1, fields[1].utf16.count == 1 else {
				throw WordDataError("charset.txt: malformed line « \(line) »")
			}
			let small = fields[0].utf16.first!
			let capital = fields[1].utf16.first!
			upper[small] = capital
			lower[capital] = small
			plain[small] = Array(fields[2].utf8)
			all.append(small)
		}
		var base = [[UInt8]](repeating: [], count: Int(all.max() ?? 0) + 1)
		for (letter, letters) in plain { base[Int(letter)] = letters }
		self.upper = upper
		self.lower = lower
		self.base = base
		self.all = all
	}

	private func plain(_ letter: UInt16) -> [UInt8] {
		Int(letter) < base.count ? base[Int(letter)] : []
	}

	/// The word in lower case, or nil when it holds something else than letters and apostrophes.
	public func toLower(_ word: Units) -> Units? {
		var out = Units()
		out.reserveCapacity(word.count)
		for c in word {
			if c == Letters.straightApostrophe || c == Letters.apostrophe {
				out.append(Letters.apostrophe)
			} else if !plain(c).isEmpty {
				out.append(c)
			} else if let small = lower[c] {
				out.append(small)
			} else {
				return nil
			}
		}
		return out
	}

	/// A lower-case word without its accents and apostrophes, in ASCII.
	public func fold(_ word: Units) -> [UInt8] {
		var out = [UInt8]()
		out.reserveCapacity(word.count + 1)
		for c in word { out.append(contentsOf: plain(c)) }
		return out
	}

	/// Whether two lower-case letters differ by their accent only.
	public func sameBase(_ a: UInt16, _ b: UInt16) -> Bool {
		let first = plain(a)
		return !first.isEmpty && first == plain(b)
	}

	/// Whether a lower-case letter carries an accent.
	public func isAccented(_ letter: UInt16) -> Bool {
		let letters = plain(letter)
		return !letters.isEmpty && !(letters.count == 1 && UInt16(letters[0]) == letter)
	}

	/// An accent typed on purpose is kept; one left out is forgiven.
	public func keepsAccents(_ typed: Units, _ word: Units) -> Bool {
		for (asked, given) in zip(typed, word) where asked != given {
			if isAccented(asked) { return false }
			if !sameBase(asked, given) { return true }
		}
		return true
	}

	/// How a word is written. A single capital is a first capital.
	public func shape(_ word: Units) -> Shape {
		var capitals = 0
		var letters = 0
		for c in word {
			let isCapital = lower[c] != nil
			if isCapital { capitals += 1 }
			if isCapital || !plain(c).isEmpty { letters += 1 }
		}
		if capitals == 0 { return .lower }
		if capitals == 1, let first = word.first, lower[first] != nil { return .title }
		return capitals == letters ? .upper : .mixed
	}

	/// Writes a word the way another was typed; a word that has its own capitals keeps them.
	public func write(_ word: Units, _ shape: Shape) -> Units {
		switch shape {
		case .upper: return word.map { upper[$0] ?? $0 }
		case .title:
			guard let first = word.first else { return word }
			return [upper[first] ?? first] + word.dropFirst()
		case .lower, .mixed: return word
		}
	}
}
