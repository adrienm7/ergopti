// apps/ergoptia/src/ios/src/core/Phrases.swift

import Foundation

/// Which phrases are typed often enough to become hotstrings: the rules of phrases.json, that Android follows too. The
/// counts hold prints and never a text: who counts says the print and the day.
public struct Phrases: Decodable, Sendable {
	/// How often a phrase was typed.
	public struct Count: Codable, Equatable, Sendable {
		let print: String
		/// None once the user wants no more of it.
		var times: Int
		var day: Int

		var isRefused: Bool { times == 0 }
	}

	private let ends, refused: [String]
	private let words, letters, longest, times, forgetDays, most: Int
	private let byHand: Double

	public init(json: Data) throws { self = try JSONDecoder().decode(Phrases.self, from: json) }

	/// Whether a phrase ends with what this key wrote.
	public func isEnd(key: String) -> Bool { key.contains(where: isEnd) }

	private func isEnd(_ sign: Character) -> Bool { sign.isNewline || ends.contains(String(sign)) }

	/// The phrase that ends where this text does, or nil when it does not count.
	public func phrase(endingIn text: String) -> String? {
		var body = Substring(text)
		while let last = body.last, isEnd(last) { body.removeLast() }
		guard body.endIndex < text.endIndex else { return nil }
		let start = body.lastIndex(where: isEnd).map(body.index(after:)) ?? body.startIndex
		let phrase = text[start...].trimmingCharacters(in: .whitespacesAndNewlines)
		return fits(phrase) ? phrase : nil
	}

	private func fits(_ phrase: String) -> Bool {
		guard phrase.utf16.count <= longest, !refused.contains(where: phrase.contains) else { return false }
		// A card, a code or a date.
		guard !phrase.unicodeScalars.contains(where: { $0.properties.generalCategory == .decimalNumber }) else { return false }
		let written = phrase.split(whereSeparator: \.isWhitespace).filter { $0.contains(where: \.isLetter) }
		return written.count >= words && Self.letters(phrase) >= letters
	}

	private static func letters(_ text: String) -> Int { text.reduce(0) { $0 + ($1.isLetter ? 1 : 0) } }

	/// Whether the keys wrote enough of a phrase, so that a text pasted or written by a hotstring does not count.
	public func isByHand(_ phrase: String, struck: Int) -> Bool { Double(struck) >= Double(Self.letters(phrase)) * byHand }

	/// What two typings of a phrase have in common.
	public func same(_ phrase: String) -> String {
		var body = Substring(phrase)
		while let last = body.last, isEnd(last) || last.isWhitespace { body.removeLast() }
		return body.split(whereSeparator: \.isWhitespace).joined(separator: " ").replacingOccurrences(of: "’", with: "'").lowercased()
	}

	/// Counts one typing.
	///
	/// - Parameter free: Whether one can be proposed now; else it is at its next typing.
	/// - Returns: Whether the phrase is now to be proposed, and then it is counted no more.
	public func typed(_ print: String, in counts: inout [Count], day: Int, free: Bool) -> Bool {
		counts.removeAll { !$0.isRefused && day - $0.day > forgetDays }
		let index = counts.firstIndex { $0.print == print } ?? counts.endIndex
		if index == counts.endIndex { counts.append(Count(print: print, times: 1, day: day)) } else {
			counts[index].day = day
			if counts[index].isRefused { return false }
			counts[index].times += 1
		}
		if counts[index].times >= times {
			if free {
				counts.remove(at: index)
				return true
			}
			counts[index].times -= 1
		}
		trim(&counts)
		return false
	}

	/// The user wants no more of this one.
	public func refuse(_ print: String, in counts: inout [Count], day: Int) {
		counts.removeAll { $0.print == print }
		counts.append(Count(print: print, times: 0, day: day))
		trim(&counts)
	}

	/// Those typed last stay.
	private func trim(_ counts: inout [Count]) {
		guard counts.count > most else { return }
		let kept = Set(counts.sorted { $0.day > $1.day }.prefix(most).map(\.print))
		counts.removeAll { !kept.contains($0.print) }
	}
}
