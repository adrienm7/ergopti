// apps/ergoptia/src/ios/src/core/SumTokens.swift

import Foundation

/// What says that a text is no sum: a sign out of place, a division by zero, a date.
struct NoSum: Error {}

/// The text of a sum, cut into numbers, names and signs.
struct SumTokens {
	enum Kind: Equatable {
		case number(Decimal)
		case superscript(Decimal)
		case constant(String)
		case function(String)
		case sign(Character)
	}

	struct Token {
		let kind: Kind
		/// How many digits a whole number has, 0 for any other.
		var digits = 0
		/// Whether it is the « : » of « 10 : 4 » and of « 12:30 ».
		var isColon = false
		/// Whether no space stands before it.
		var isTight = true
	}

	/// An exponent longer than this is past what a sum may reach.
	private static let exponentDigits = Tuning.Sums.exponentDigits
	/// How the parser knows each look-alike of a sign.
	private static let plain: [Character: Character] = [
		"+": "+", "-": "-", "−": "-", "–": "-", "*": "*", "×": "*", "/": "/", "÷": "/", ":": "/", "^": "^", "%": "%", "(": "(",
		")": ")", "√": "√", "π": "π", "!": "!", "°": "°", ";": ";",
	]

	private(set) var all: [Token] = []
	private(set) var hasComma = false
	private(set) var hasPoint = false

	private let text: SumText
	private let isDecimalComma, hasSemicolon: Bool
	/// For each open parenthesis, whether it is one of min, max or round.
	private var calls: [Bool] = []
	private var at: Int

	init(_ text: SumText, from: Int, isDecimalComma: Bool) throws {
		self.text = text
		self.isDecimalComma = isDecimalComma
		hasSemicolon = text.text[from...].contains(";")
		at = from
		var isTight = true
		while at < text.end {
			if text.isSpace(at) {
				at += 1
				isTight = false
				continue
			}
			var token = try next()
			if token.kind == .sign("(") {
				var takesSeveral = false
				if case .function(let name)? = all.last?.kind { takesSeveral = SumFunctions.several.contains(name) }
				calls.append(takesSeveral)
			} else if token.kind == .sign(")") {
				_ = calls.popLast()
			}
			token.isTight = isTight
			isTight = true
			all.append(token)
		}
	}

	/// Whether the comma here parts two arguments: inside min, max and round, when a space follows it or where the
	/// language writes a point; never beside a semicolon.
	private var parts: Bool {
		text[at] == "," && calls.last == true && !hasSemicolon && (!isDecimalComma || text.isSpace(at + 1))
	}

	private mutating func next() throws -> Token {
		if text.isDigit(at) || (text.isMark(at) && text.isDigit(at + 1) && !parts) { return try number() }
		if text.raised(at) != nil { return try superscript() }
		if text.isLetter(at) { return try word() }
		let sign = text.text[at]
		// « 5 != » compares, in every programming language.
		if sign == "!" && at == text.end - 1 { throw NoSum() }
		let isPart = parts
		at += 1
		if isPart { return Token(kind: .sign(";")) }
		if sign == "*" && text[at] == "*" {
			at += 1
			return Token(kind: .sign("^"))
		}
		guard let plain = SumTokens.plain[sign] else { throw NoSum() }
		return Token(kind: .sign(plain), isColon: sign == ":")
	}

	/// A run of digits, with the thousands a space parts: a group after a space holds three digits, the ones before it
	/// three at most.
	private mutating func run() -> String {
		var (digits, group) = ("", 0)
		while true {
			if text.isDigit(at) {
				digits.append(text.text[at])
				group += 1
			} else if text.isSpace(at), (1...3).contains(group), (1...3).allSatisfy({ text.isDigit(at + $0) }), !text.isDigit(at + 4) {
				group = 0
			} else {
				return digits
			}
			at += 1
		}
	}

	private mutating func number() throws -> Token {
		var written = run()
		var whole = written.count
		if text.isMark(at), !parts, !text.isSpace(at + 1) {
			if text[at] == "," { hasComma = true } else { hasPoint = true }
			at += 1
			whole = 0
			written += text.isDigit(at) ? "." + run() : ""
		}
		if text.isExponent(at) {
			at += 1
			whole = 0
			written += "e"
			if !text.isDigit(at) {
				if text.isMinus(at) { written += "-" }
				at += 1
			}
			let from = at
			while text.isDigit(at) { at += 1 }
			if at - from > SumTokens.exponentDigits { throw NoSum() }
			written += String(text.text[from..<at])
		}
		if written.hasPrefix(".") { written = "0" + written }
		guard let value = Decimal(string: written, locale: Locale(identifier: "en_US_POSIX")) else { throw NoSum() }
		return Token(kind: .number(try SumFunctions.bounded(value)), digits: whole)
	}

	/// Several superscripts are one exponent.
	private mutating func superscript() throws -> Token {
		var written = ""
		while let raised = text.raised(at) {
			written.append(raised)
			at += 1
		}
		guard let value = Int(written) else { throw NoSum() }
		return Token(kind: .superscript(Decimal(value)))
	}

	private mutating func word() throws -> Token {
		let letters = text.letters(from: at)
		at = letters.upperBound
		switch text.kind(letters) {
		case .times: return Token(kind: .sign("*"))
		case .constant(let name): return Token(kind: .constant(name))
		case .function(let name): return Token(kind: .function(name))
		case .exponent, nil: throw NoSum()
		}
	}

	private func digits(_ i: Int) -> Int { all.indices.contains(i) ? all[i].digits : 0 }

	private func isTight(_ i: Int, _ count: Int) -> Bool {
		i + count <= all.count && all[(i + 1)..<(i + count)].allSatisfy(\.isTight)
	}

	/// Whether a date or a time begins at this token: « 31/12/2026 », « 2026-12-31 », « 12:30 ». Three numbers parted by
	/// dashes are one only when one is a year.
	private func isMoment(_ i: Int) -> Bool {
		let (first, second, third) = (digits(i), digits(i + 2), digits(i + 4))
		guard first > 0, second > 0, isTight(i, 3) else { return false }
		let sign = all[i + 1]
		guard sign.kind == .sign("/") || sign.kind == .sign("-") else { return false }
		if sign.isColon { return first <= 2 && second == 2 }
		guard third > 0, all[i + 3].kind == sign.kind, isTight(i, 5), second <= 2 else { return false }
		return (first == 4 && third <= 2) || (first <= 2 && third == 4) || (sign.kind == .sign("/") && first <= 2 && third == 2)
	}

	/// Whether it holds a date or a time.
	var hasMoment: Bool { all.indices.contains(where: isMoment) }
}
