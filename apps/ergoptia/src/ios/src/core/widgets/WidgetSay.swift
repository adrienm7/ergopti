// apps/ergoptia/src/ios/src/core/widgets/WidgetSay.swift

import Foundation

/// The texts of the widgets in one language, with its numbers, its dates and its hours.
public struct WidgetSay: Sendable {
	/// How long the name of a day is.
	enum Width { case whole, short, letter }

	/// The languages there are texts of, the last one for whoever reads another.
	public static let languages = ["fr", "en"]

	private let texts: [String: String]
	let locale: Locale

	/// - Parameters:
	///   - strings: The file of texts of its language, « Widgets.strings ».
	///   - locale: The language of the texts, with the country of the phone.
	public init(strings: Data, locale: Locale) throws {
		guard let texts = try PropertyListSerialization.propertyList(from: strings, format: nil) as? [String: String] else {
			throw KeyboardDataError("no texts of the widgets")
		}
		(self.texts, self.locale) = (texts, locale)
	}

	/// The language to speak on a phone, by those it prefers.
	public static func language(_ preferred: [String]) -> String {
		let codes = preferred.map { String($0.prefix { $0 != "-" && $0 != "_" }) }
		return codes.first(where: languages.contains) ?? languages.last!
	}

	public func callAsFunction(_ name: String) -> String {
		guard let text = texts[name] else { preconditionFailure("no text \(name)") }
		return text
	}

	/// A text with its values, each in the place of its name between braces.
	func callAsFunction(_ name: String, _ values: KeyValuePairs<String, String>) -> String {
		values.reduce(self(name)) { $0.replacingOccurrences(of: "{\($1.key)}", with: $1.value) }
	}

	private func begun(_ text: String) -> String { text.prefix(1).uppercased(with: locale) + text.dropFirst() }

	/// A text that begins a line, for one that is otherwise inside a sentence.
	func first(_ name: String) -> String { begun(self(name)) }

	public func number(_ value: Int) -> String { value.formatted(.number.locale(locale)) }

	/// - Parameter places: How many digits after the point.
	private func share(_ value: Double, places: Int) -> String {
		value.formatted(.percent.precision(.fractionLength(places)).locale(locale))
	}

	func percent(_ value: Int) -> String { share(Double(value) / 100, places: 0) }

	/// A share of a thousand, with its tenth.
	func permille(_ value: Int) -> String { share(Double(value) / 1000, places: 1) }

	/// A difference, with its sign.
	func signed(_ value: Int, isPercent: Bool) -> String {
		let size = isPercent ? percent(abs(value)) : number(abs(value))
		return value == 0 ? size : (value > 0 ? "+" : "−") + size
	}

	private func written(_ date: Date, _ pattern: String) -> String {
		let formatter = DateFormatter()
		formatter.locale = locale
		formatter.calendar = Calendar(identifier: .gregorian)
		formatter.timeZone = TimeZone(identifier: "UTC")
		formatter.setLocalizedDateFormatFromTemplate(pattern)
		return formatter.string(from: date)
	}

	/// A day by its number since 1970, as the country writes it.
	func date(_ day: Int, _ pattern: String) -> String { written(DayNumber.date(day), pattern) }

	/// « 31 décembre ».
	func day(_ name: String) -> String { date(DayNumber.of(name), "dMMMM") }

	/// « 15 h » or « 3 PM ».
	func hour(_ hour: Int) -> String {
		let date = Date(timeIntervalSince1970: Double(hour) * 3600)
		let text = written(date, "j")
		// Where the country writes the number alone, « 15 » would not be read as an hour.
		return text.count > 2 ? text : written(date, "jmm")
	}

	/// The name of a day by its place in the week of the country.
	func weekday(_ column: Int, weekStart: Int, _ width: Width) -> String {
		var calendar = Calendar(identifier: .gregorian)
		calendar.locale = locale
		// These lists begin on Sunday.
		let at = (column + weekStart) % 7
		switch width {
		case .whole: return begun(calendar.standaloneWeekdaySymbols[at])
		case .short:
			let name = calendar.shortStandaloneWeekdaySymbols[at]
			return begun(name.hasSuffix(".") ? String(name.dropLast()) : name)
		case .letter: return begun(calendar.veryShortStandaloneWeekdaySymbols[at])
		}
	}

	/// The name of a language in that of the texts.
	func language(_ code: String) -> String { begun(locale.localizedString(forLanguageCode: code) ?? code) }

	/// The name of a theme: that of the colors every widget may wear, or its own.
	func theme(_ id: String) -> String { self((["light", "dark"].contains(id) ? "option.color_" : "theme.") + id) }

	/// The first day of the week of the country, 1 for Monday.
	public static func weekStart(_ locale: Locale) -> Int {
		var calendar = Calendar(identifier: .gregorian)
		calendar.locale = locale
		// Foundation counts from Sunday, 1.
		return (calendar.firstWeekday + 5) % 7 + 1
	}
}
