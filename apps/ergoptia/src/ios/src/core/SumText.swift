// apps/ergoptia/src/ios/src/core/SumText.swift

import Foundation

/// Where the sum that a text ends with begins, and what its letters are. The rule of typed_sum.lua.
struct SumText {
	/// What a run of letters is in a sum.
	enum Word: Equatable {
		/// The « e » of « 1e3 ».
		case exponent
		/// An « x » between two numbers.
		case times
		case constant(String)
		case function(String)
	}

	private static let superscripts: [Character: Character] = [
		"⁰": "0", "¹": "1", "²": "2", "³": "3", "⁴": "4", "⁵": "5", "⁶": "6", "⁷": "7", "⁸": "8", "⁹": "9", "⁻": "-",
	]
	private static let digits: ClosedRange<Character> = "0"..."9"
	private static let marks = Set(".,")
	private static let minuses = Set("-−–")
	private static let signs = Set("+-−–*×/÷:^%()√π")
	/// What ends a value, beside a digit and a superscript, so that a sign may follow it at once.
	private static let valueEnds = Set(")π!°")
	/// What a value begins with, beside a digit, a letter and a minus.
	private static let valueStarts = Set("(√π")
	/// The code points past the first plane: an emoji that touches a number is no sum.
	private static let pastFirstPlane: UInt32 = 0xFFFF

	/// The text before « = ».
	let text: [Character]
	/// The functions by their names in every language, in lower case.
	let names: [String: String]

	var end: Int { text.count }

	subscript(_ i: Int) -> Character? { text.indices.contains(i) ? text[i] : nil }

	func isDigit(_ i: Int) -> Bool { self[i].map(SumText.digits.contains) ?? false }

	func isMark(_ i: Int) -> Bool { self[i].map(SumText.marks.contains) ?? false }

	func isMinus(_ i: Int) -> Bool { self[i].map(SumText.minuses.contains) ?? false }

	func isSpace(_ i: Int) -> Bool { self[i].map { $0.isWhitespace && !$0.isNewline } ?? false }

	func isLetter(_ i: Int) -> Bool {
		guard let sign = self[i], sign != "π" else { return false }
		return sign.isLetter || sign.unicodeScalars.first!.value > SumText.pastFirstPlane
	}

	/// What a superscript raises to, a digit or a minus; nil for any other sign.
	func raised(_ i: Int) -> Character? { self[i].flatMap { SumText.superscripts[$0] } }

	private func endsValue(_ i: Int) -> Bool {
		isDigit(i) || raised(i) != nil || (self[i].map(SumText.valueEnds.contains) ?? false)
	}

	private func past(_ i: Int, _ step: Int) -> Int {
		var i = i
		while isSpace(i) { i += step }
		return i
	}

	func word(_ letters: Range<Int>) -> String { String(text[letters]) }

	/// The run of letters that begins there.
	func letters(from first: Int) -> Range<Int> {
		var last = first
		while isLetter(last) { last += 1 }
		return first..<last
	}

	/// The run of letters that ends there, included.
	private func letters(to last: Int) -> Range<Int> {
		var first = last + 1
		while isLetter(first - 1) { first -= 1 }
		return first..<(last + 1)
	}

	/// Whether the « x » there stands between two numbers.
	private func isTimes(_ i: Int) -> Bool {
		let (before, after) = (past(i - 1, -1), past(i + 1, 1))
		let constant = word(letters(to: before))
		guard endsValue(before) || constant == "e" || constant.lowercased() == "pi" else { return false }
		return isDigit(after) || isMark(after) || isLetter(after) || isMinus(after)
			|| (self[after].map(SumText.valueStarts.contains) ?? false)
	}

	/// Whether the « e » there is the exponent of the number it touches: « 1e3 », « 1,5E-3 ».
	func isExponent(_ i: Int) -> Bool {
		guard self[i] == "e" || self[i] == "E", isDigit(i - 1) else { return false }
		return isDigit(isMinus(i + 1) || self[i + 1] == "+" ? i + 2 : i + 1)
	}

	/// What these letters are, or nil for a word of the text.
	func kind(_ letters: Range<Int>) -> Word? {
		let word = word(letters)
		let name = word.lowercased()
		if letters.count == 1, isExponent(letters.lowerBound) { return .exponent }
		if word == "x" { return isTimes(letters.lowerBound) ? .times : nil }
		if self[letters.upperBound] == "(" { return names[name].map(Word.function) }
		if isDigit(letters.upperBound) { return nil }
		if name == "pi" { return .constant(name) }
		// « 2e » is « second » in French, and « E » is any capital.
		return word == "e" && !endsValue(letters.lowerBound - 1) ? .constant(word) : nil
	}

	/// Where the sum begins, or nil when a name or a number stands right before it.
	func start() -> Int? {
		guard var from = reach() else { return nil }
		while from < end, opens(from) { from += 1 }
		if self[from - 1] == "_" || isLetter(from - 1) || isDigit(from - 1) || raised(from - 1) != nil { return nil }
		// A lone « e » after a word is a letter of the text, not 2.718…
		return self[from] == "e" && isLetter(past(from - 1, -1)) ? nil : from
	}

	/// How far back what a sum may hold goes; nil when it stops at the half of something.
	private func reach() -> Int? {
		var (at, depth) = (end, 0)
		while at > 0 {
			let last = at - 1
			let sign = text[last]
			if isLetter(last) {
				let run = letters(to: last)
				if kind(run) == nil {
					// An « x » that multiplies nothing is an unknown: « 2x + 3 = ».
					let word = word(run)
					// « sin (3+4) » and « 5 min (3+4) » are no functions, and no sum either.
					let isSpaced = names[word.lowercased()] != nil && self[past(at, 1)] == "("
					return word == "x" || isSpaced ? nil : at
				}
				at = run.lowerBound
				continue
			}
			if sign == ")" { depth += 1 }
			if sign == "(" { depth -= 1 }
			if sign == ";" {
				if depth <= 0 { return at }
			} else if sign == "!" || sign == "°" || raised(last) != nil {
				if !endsValue(last - 1) { return at }
			} else if !isDigit(last), !isSpace(last), !isMark(last), !SumText.signs.contains(sign) {
				return at
			}
			at = last
		}
		return at
	}

	/// Whether this sign belongs to the text before the sum: « Total : 12 + 3 = », the dash of a list. A comma or a point
	/// at once before a digit is that number's: « .5 + 1 = ».
	private func opens(_ i: Int) -> Bool {
		isSpace(i) || self[i] == ":" || self[i] == ")" || ((isMark(i) || isMinus(i)) && isSpace(i + 1))
	}
}
