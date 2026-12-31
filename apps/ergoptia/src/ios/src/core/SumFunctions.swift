// apps/ergoptia/src/ios/src/core/SumFunctions.swift

import Foundation

/// The functions, the powers and the factorials of a sum.
enum SumFunctions {
	/// Those that take several arguments, which a comma may part.
	static let several: Set<String> = ["min", "max", "round"]
	/// Those of an angle, in radians unless « ° » is written.
	static let angled: Set<String> = ["sin", "cos", "tan"]

	/// The largest magnitude of a number or a step: a Decimal holds 38 digits.
	private static let largest = Decimal(sign: .plus, exponent: 38, significand: 1)
	/// Below this, a sine or a cosine is the zero its angle stands for.
	private static let nearZero = 1e-14
	private static let mostPower = Decimal(Tuning.Sums.mostPower)
	private static let mostFactorial = Decimal(Tuning.Sums.mostFactorial)
	private static let mostPlaces = Decimal(Tuning.Sums.digits)

	static func bounded(_ value: Decimal) throws -> Decimal {
		if value.isNaN || abs(value) >= largest { throw NoSum() }
		return value
	}

	private static func double(_ value: Decimal) -> Double { NSDecimalNumber(decimal: value).doubleValue }

	/// What a computation in doubles gives, with the fifteen digits they hold for certain.
	private static func exact(_ value: Double) throws -> Decimal {
		guard value.isFinite, let read = Decimal(string: String(format: "%.14e", value), locale: Locale(identifier: "en_US_POSIX"))
		else { throw NoSum() }
		return try bounded(read)
	}

	/// The value rounded to some decimals, a half away from zero.
	private static func rounded(_ value: Decimal, _ places: Int) -> Decimal {
		var (exact, rounded) = (value, Decimal())
		NSDecimalRound(&rounded, &exact, places, .plain)
		return rounded
	}

	private static func isWhole(_ value: Decimal) -> Bool { rounded(value, 0) == value }

	static func power(_ base: Decimal, _ exponent: Decimal) throws -> Decimal {
		// 0^0 has no value, a root of a negative number none here.
		if (base == 0 && exponent <= 0) || (base < 0 && !isWhole(exponent)) { throw NoSum() }
		guard isWhole(exponent), abs(exponent) <= mostPower else { return try exact(pow(double(base), double(exponent))) }
		var product: Decimal = 1
		let factor = exponent < 0 ? 1 / base : base
		for _ in 0..<Int(double(abs(exponent))) { product = try bounded(product * factor) }
		return product
	}

	static func factorial(_ value: Decimal) throws -> Decimal {
		guard value >= 0, value <= mostFactorial, isWhole(value) else { throw NoSum() }
		var product: Decimal = 1
		for factor in 0..<Int(double(value)) { product *= Decimal(factor + 1) }
		return try bounded(product)
	}

	static func root(_ value: Decimal) throws -> Decimal {
		if value < 0 { throw NoSum() }
		return try exact(double(value).squareRoot())
	}

	/// A sine or a cosine, its zeros exact.
	private static func wave(_ value: Double) -> Double { abs(value) < nearZero ? 0 : value }

	/// The value of a function. min and max take two arguments at least: « 5 min(3) » is no minimum.
	static func call(_ name: String, _ arguments: [Decimal]) throws -> Decimal {
		if name == "min" || name == "max" {
			guard arguments.count > 1, let value = name == "min" ? arguments.min() : arguments.max() else { throw NoSum() }
			return value
		}
		guard let first = arguments.first, arguments.count <= (name == "round" ? 2 : 1) else { throw NoSum() }
		let value = double(first)
		switch name {
		case "abs": return abs(first)
		case "round":
			let places = arguments.count > 1 ? arguments[1] : 0
			guard places >= 0, places <= mostPlaces, isWhole(places) else { throw NoSum() }
			return rounded(first, Int(double(places)))
		case "sqrt": return try root(first)
		case "exp": return try exact(exp(value))
		case "ln": return try exact(log(value))
		case "log": return try exact(log10(value))
		case "sin": return try exact(wave(sin(value)))
		case "cos": return try exact(wave(cos(value)))
		case "tan": return try exact(wave(sin(value)) / wave(cos(value)))
		default: throw NoSum()
		}
	}
}
