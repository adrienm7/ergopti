// apps/ergoptia/src/ios/src/core/Sum.swift

import Foundation

/// The result of what is written before « = »: numbers, + − × ÷, parentheses and percents, with their usual order.
/// It answers as Sum.java does on Android.
struct Sum {
	/// More digits than anyone reads at a glance.
	private static let digits = 12
	private static let minuses = Set("-−–")
	private static let times = Set("*×x")
	private static let divides = Set("/÷:")
	private static let numbers = Set("0123456789")
	/// What parts a text from the sum it introduces, beside spaces.
	private static let openings = Set(":,.)")
	private static let belongings = numbers.union(minuses).union(times).union(divides).union(".,()%+")

	private let signs: [Character]
	private var at = 0
	private var hasWorked = false

	private init(_ signs: [Character]) { self.signs = signs }

	/// The result of the sum that this text ends with, « = » included, or nil when it ends with none.
	/// - Parameter separator: What parts the decimals when the sum has none.
	static func result(of text: String, separator: String) -> String? {
		var signs = Array(text)
		while signs.last?.isWhitespace == true { signs.removeLast() }
		guard signs.popLast() == "=" else { return nil }
		var from = signs.count
		while from > 0, belongs(signs[from - 1]) { from -= 1 }
		// « Total : 12 + 3 = », or a line of a list, which begins with a dash.
		while from < signs.count, opens(signs, from) { from += 1 }
		// « x » is a times sign between numbers only, and what follows a letter is no sum: « f(2) = », « max2+1 = ».
		if from > 0, signs[from - 1].isLetter || signs[from - 1].isNumber { return nil }
		let sum = signs[from...].filter { !$0.isWhitespace }
		let hasComma = sum.contains(",")
		let hasPoint = sum.contains(".")
		// Both: one of them parts the thousands, and nothing says which.
		if hasComma && hasPoint { return nil }
		var reader = Sum(sum.map { $0 == "," ? "." : $0 })
		guard let value = reader.terms(), reader.at == reader.signs.count, reader.hasWorked, let written = written(value) else {
			return nil
		}
		let isComma = hasComma || (!hasPoint && separator == ",")
		return isComma ? written.replacingOccurrences(of: ".", with: ",") : written
	}

	/// The number with the digits kept, or nil when it is too long to be read, or no number: divided by nothing.
	private static func written(_ value: Decimal) -> String? {
		if value.isNaN { return nil }
		if value == 0 { return "0" }
		// A power of ten above the value gives the place of its first digit.
		let whole = "\(abs(value.significand))".count + value.exponent
		var (exact, rounded) = (value, Decimal())
		NSDecimalRound(&rounded, &exact, digits - whole, .plain)
		let text = "\(rounded)"
		return text.count > 2 * digits ? nil : text
	}

	private static func belongs(_ sign: Character) -> Bool {
		belongings.contains(sign) || (sign.isWhitespace && !sign.isNewline)
	}

	/// Whether this sign belongs to the text before the sum.
	private static func opens(_ signs: [Character], _ i: Int) -> Bool {
		let isApart = i + 1 < signs.count && signs[i + 1].isWhitespace
		return signs[i].isWhitespace || openings.contains(signs[i]) || (minuses.contains(signs[i]) && isApart)
	}

	private func isNext(_ among: Set<Character>) -> Bool { at < signs.count && among.contains(signs[at]) }

	/// Goes past the next sign when it is one of these.
	private mutating func take(_ among: Set<Character>) -> Bool {
		guard isNext(among) else { return false }
		at += 1
		return true
	}

	private mutating func terms() -> Decimal? {
		guard var value = factors(of: nil) else { return nil }
		var isPlus = take(["+"])
		while isPlus || take(Sum.minuses) {
			hasWorked = true
			guard let next = factors(of: value) else { return nil }
			value = isPlus ? value + next : value - next
			isPlus = take(["+"])
		}
		return value
	}

	/// - Parameter whole: What a percent alone is taken from: « 80 + 10 % » is 88.
	private mutating func factors(of whole: Decimal?) -> Decimal? {
		guard var value = one() else { return nil }
		var isAlone = true
		var isTimes = take(Sum.times)
		while isTimes || take(Sum.divides) {
			(hasWorked, isAlone) = (true, false)
			guard let next = one().map({ percent($0, of: nil) }), isTimes || next != 0 else { return nil }
			value = isTimes ? value * next : value / next
			isTimes = take(Sum.times)
		}
		return percent(value, of: isAlone ? whole : nil)
	}

	private mutating func percent(_ value: Decimal, of whole: Decimal?) -> Decimal {
		guard take(["%"]) else { return value }
		hasWorked = true
		return value / 100 * (whole ?? 1)
	}

	private mutating func one() -> Decimal? {
		if take(Sum.minuses) { return one().map { -$0 } }
		if take(["("]) {
			let value = terms()
			return take([")"]) ? value : nil
		}
		let from = at
		while isNext(Sum.numbers) || isNext(["."]) { at += 1 }
		let number = String(signs[from..<at])
		// Read alone, « 1.2.3 » would be 1.2: it is a version or a date.
		guard number.contains(where: { $0 != "." }), number.filter({ $0 == "." }).count <= 1 else { return nil }
		return Decimal(string: number, locale: Locale(identifier: "en_US_POSIX"))
	}
}
