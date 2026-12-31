// apps/ergoptia/src/ios/src/core/Dates.swift

import Foundation

/// The hotstrings that write today's date, those of the computers: td★, dt★ and date★ (dates.json). Their text changes
/// every day, so they are no line of a family's file; the settings show them as one more family.
public struct Dates: Decodable, Sendable {
	/// The family they are in the settings, and the name Android gives that choice.
	static let family = "dates"

	private struct Rule: Decodable, Sendable {
		let trigger, format: String
	}

	private let rules: [Rule]
	private let weekdays: [String]
	private let months: [String]

	init(json: Data) throws { self = try JSONDecoder().decode(Dates.self, from: json) }

	/// What the star typed after a text replaces with the date of a day, or nil.
	func match(_ before: String, _ key: String, on day: DateComponents) -> Hotstrings.Edit? {
		guard key == Hotstrings.magic else { return nil }
		let scalars = before.unicodeScalars
		let found = rules.first { rule in
			let start = scalars.dropLast(rule.trigger.unicodeScalars.count)
			// An abbreviation is a whole word: « update★ » writes no date.
			return Casing.lower(String(scalars.suffix(rule.trigger.unicodeScalars.count))) == rule.trigger
				&& start.last.map(Hotstrings.isInWord) != true
		}
		return found.map { rule in
			Hotstrings.Edit(
				remove: rule.trigger.utf16.count, insert: write(day, as: rule.format), restore: String(scalars.suffix(rule.trigger.unicodeScalars.count)))
		}
	}

	/// A day in a format of dates.json: YYYY, MM, DD, D, dddd and MMMM; every other character stays.
	private func write(_ day: DateComponents, as format: String) -> String {
		let (year, month, date) = (day.year!, day.month!, day.day!)
		func padded(_ number: Int, _ digits: Int) -> String {
			let text = String(number)
			return String(repeating: "0", count: max(0, digits - text.count)) + text
		}
		// The longest first: MM is no month alone in MMMM.
		let parts = [
			("YYYY", padded(year, 4)), ("MMMM", months[month - 1]), ("dddd", weekdays[day.weekday! - 1]),
			("MM", padded(month, 2)), ("DD", padded(date, 2)), ("D", String(date)),
		]
		var (left, out) = (Substring(format), "")
		while let first = left.first {
			let part = parts.first { left.hasPrefix($0.0) }
			out += part?.1 ?? String(first)
			left = left.dropFirst(part?.0.count ?? 1)
		}
		return out
	}
}
