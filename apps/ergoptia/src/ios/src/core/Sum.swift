// apps/ergoptia/src/ios/src/core/Sum.swift

import Foundation

/// The result of what is written before « = »: numbers, + − × ÷, powers, parentheses, percents and functions, with their
/// usual order. The rule of typed_sum.lua, held to the same cases as every system.
struct Sum {
	/// More digits than anyone reads at a glance.
	private static let digits = Tuning.Sums.digits
	private static let pi = Decimal(string: "3.14159265358979323846")!
	private static let e = Decimal(string: "2.71828182845904523536")!
	/// One degree, in radians.
	private static let degree = pi / 180

	private let tokens: [SumTokens.Token]
	private var at = 0
	private var hasWorked = false
	/// How many functions of an angle hold what is read.
	private var angles = 0

	private init(_ tokens: [SumTokens.Token]) { self.tokens = tokens }

	/// The result of the sum that this text ends with, « = » included, or nil when it ends with none.
	/// - Parameters:
	///   - separator: What parts the decimals when the sum has none.
	///   - names: The functions by their names in every language, in lower case.
	static func result(of text: String, separator: String, names: [String: String]) -> String? {
		var signs = Array(text)
		while signs.last?.isWhitespace == true { signs.removeLast() }
		guard signs.popLast() == "=" else { return nil }
		let text = SumText(text: signs, names: names)
		guard let from = text.start(), let read = try? SumTokens(text, from: from, isDecimalComma: separator == ",") else { return nil }
		// Both: one of them parts the thousands, and nothing says which.
		if (read.hasComma && read.hasPoint) || read.hasMoment { return nil }
		var reader = Sum(read.all)
		guard let value = try? reader.terms(), reader.at == read.all.count, reader.hasWorked, let written = written(value) else {
			return nil
		}
		let isComma = read.hasComma || (!read.hasPoint && separator == ",")
		return isComma ? written.replacingOccurrences(of: ".", with: ",") : written
	}

	/// The number with the digits kept, or nil when it is too long to be read.
	private static func written(_ value: Decimal) -> String? {
		if value == 0 { return "0" }
		// A power of ten above the value gives the place of its first digit.
		let whole = "\(abs(value.significand))".count + value.exponent
		var (exact, rounded) = (value, Decimal())
		NSDecimalRound(&rounded, &exact, digits - whole, .plain)
		let text = "\(rounded)"
		return text.count > 2 * digits ? nil : text
	}

	private var next: SumTokens.Kind? { at < tokens.count ? tokens[at].kind : nil }

	/// Goes past the next token when it is this sign.
	private mutating func take(_ sign: Character) -> Bool {
		guard next == .sign(sign) else { return false }
		at += 1
		return true
	}

	private mutating func close() throws { if !take(")") { throw NoSum() } }

	private mutating func terms() throws -> Decimal {
		var value = try factors(of: nil)
		while true {
			let isPlus = take("+")
			guard isPlus || take("-") else { return value }
			hasWorked = true
			let other = try factors(of: value)
			value = try SumFunctions.bounded(isPlus ? value + other : value - other)
		}
	}

	/// - Parameter whole: What a percent alone is taken from: « 80 + 10 % » is 88.
	private mutating func factors(of whole: Decimal?) throws -> Decimal {
		var value = try signed()
		var (isAlone, isDivided) = (true, false)
		while true {
			if take("*") {
				value *= try percent(signed(), of: nil)
			} else if take("/") {
				isDivided = true
				let other = try percent(signed(), of: nil)
				if other == 0 { throw NoSum() }
				value /= other
			} else if try isImplicit(isDivided) {
				value *= try raised()
			} else {
				return try percent(value, of: isAlone ? whole : nil)
			}
			value = try SumFunctions.bounded(value)
			(hasWorked, isAlone) = (true, false)
		}
	}

	/// Whether a product without its sign comes next: « 2(3+4) », « 2π ».
	private func isImplicit(_ isDivided: Bool) throws -> Bool {
		switch next {
		case .constant, .function, .sign("("), .sign("π"), .sign("√"): break
		default: return false
		}
		// « 6/2(1+2) » is 9 for some and 1 for others.
		if !tokens[at].isTight || isDivided || tokens[at - 1].kind == .sign("%") { throw NoSum() }
		return true
	}

	private mutating func percent(_ value: Decimal, of whole: Decimal?) throws -> Decimal {
		guard take("%") else { return value }
		hasWorked = true
		return try SumFunctions.bounded(value / 100 * (whole ?? 1))
	}

	private mutating func signed() throws -> Decimal { take("-") ? -(try signed()) : try raised() }

	/// One value and what touches it: « 5² », « 5! », « 30° ».
	private mutating func raised() throws -> Decimal {
		var value = try one()
		if case .superscript(let exponent)? = next {
			at += 1
			hasWorked = true
			value = try SumFunctions.power(value, exponent)
		} else if take("!") {
			hasWorked = true
			value = try SumFunctions.factorial(value)
		} else if take("°") {
			// Outside a sine, « 20° » is a temperature.
			if angles == 0 { throw NoSum() }
			value = value * Sum.degree
		}
		guard take("^") else { return value }
		hasWorked = true
		return try SumFunctions.power(value, signed())
	}

	private mutating func one() throws -> Decimal {
		guard let kind = next else { throw NoSum() }
		at += 1
		switch kind {
		case .number(let value): return value
		case .constant(let name): return name == "e" ? Sum.e : Sum.pi
		case .sign("π"): return Sum.pi
		case .function(let name): return try call(name)
		case .sign("√"):
			hasWorked = true
			let value = try one()
			// « √9! » is read in two ways.
			if next == .sign("!") { throw NoSum() }
			return try SumFunctions.root(value)
		case .sign("("):
			let value = try terms()
			try close()
			return value
		default: throw NoSum()
		}
	}

	private mutating func call(_ name: String) throws -> Decimal {
		hasWorked = true
		let angle = SumFunctions.angled.contains(name) ? 1 : 0
		at += 1  // Its parenthesis, which made it a function.
		angles += angle
		var arguments = [try terms()]
		while take(";") { arguments.append(try terms()) }
		try close()
		angles -= angle
		return try SumFunctions.call(name, arguments)
	}
}
