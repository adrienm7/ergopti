// apps/ergoptia/src/ios/src/core/Lessons.swift

/// Training: the hotstring that would have written what was just typed in full (Lessons.java).
struct Lessons {
	/// Fewer keys saved are not worth the look.
	private static let least = Tuning.Lessons.least
	private static let shown = Tuning.Lessons.shown

	/// The hotstrings by the last word of what they write.
	private var byEnd: [String: [Hotstrings.Entry]] = [:]

	init(_ hotstrings: Hotstrings) {
		for entry in hotstrings.all where Lessons.saves(entry) >= Lessons.least {
			let end = Lessons.last(Casing.lower(entry.output))
			if !end.isEmpty { byEnd[end, default: []].append(entry) }
		}
	}

	private static func saves(_ entry: Hotstrings.Entry) -> Int {
		entry.output.unicodeScalars.count - entry.trigger.unicodeScalars.count
	}

	/// The last word of a text, letters with apostrophes and hyphens inside.
	private static func last(_ text: String) -> String {
		let end = text.unicodeScalars.reversed().prefix { $0.isLetterOrDigit || "'’-".unicodeScalars.contains($0) }.reversed()
		return String(String.UnicodeScalarView(end.drop { !$0.isLetterOrDigit }))
	}

	/// The hotstring that saves the most keys for the end of a text, whatever its capitals; the first one among equals.
	func of(_ text: String) -> Hotstrings.Entry? {
		let lower = Casing.lower(text)
		return byEnd[Lessons.last(lower)]?.reduce(nil) { best, entry in
			let output = Array(Casing.lower(entry.output).unicodeScalars)
			let scalars = Array(lower.unicodeScalars)
			guard scalars.count >= output.count, Array(scalars.suffix(output.count)) == output,
				scalars.dropLast(output.count).last?.isLetterOrDigit != true
			else { return best }
			return best.map { Lessons.saves(entry) > Lessons.saves($0) } ?? true ? entry : best
		}
	}

	/// What the bar shows of one: the abbreviation, what it writes on one line, and the keys it saves.
	static func shown(_ entry: Hotstrings.Entry) -> String {
		let line = entry.output.split(whereSeparator: \.isWhitespace).joined(separator: " ")
		let cut = String(line.prefix(shown))
		let isCut = cut.count < line.count
		return "\(entry.trigger) → \(isCut ? cut.trimmed + "…" : line)  −\(saves(entry))"
	}
}

private extension String {
	var trimmed: String { String(reversed().drop(while: \.isWhitespace).reversed()) }
}
