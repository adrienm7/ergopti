// apps/ergoptia/src/ios/src/core/Region.swift

import ErgoptiDictionary
import Foundation

/// How one country writes a language: « colour » in Britain, « Strasse » in Switzerland. The dictionaries hold one
/// spelling; what the keyboard writes takes that of the country, and what the user types is right in both (Region.java).
public struct Region: Sendable {
	/// The choice that follows the phone.
	private static let phone = "phone"
	/// The setting of each language that several countries write.
	private static let settings = ["en": "wordsEnglish", "fr": "wordsFrench"]
	/// A stem that changes wherever it stands in the word, and not at its start alone.
	private static let anywhere: Character = "*"
	static let canada = "ca"

	private struct Stem: Sendable {
		let from, to: String
		let isAnywhere: Bool
	}

	let language: String
	private let stems: [Stem]
	private let endings: Set<String>

	/// The country a language is written for, in lower case, or nothing.
	/// - Parameter phone: The languages of the phone, as iOS lists them: « en-GB ».
	public static func country(of language: String, _ settings: Settings, phone: [String]) -> String {
		let chosen = self.settings[language].map(settings.text) ?? self.phone
		if chosen != self.phone { return chosen }
		let own = phone.lazy.map { Locale(identifier: $0).language }.first { $0.languageCode?.identifier == language }
		return own?.region?.identifier.lowercased() ?? ""
	}

	/// How a country writes a language, or nil when it writes as the dictionary does.
	init?(_ language: String, country: String, _ rules: Rules) throws {
		let groups = try rules.texts("languages.\(language).regions").map { $0.split(separator: " ").map(String.init) }
		guard !country.isEmpty, let group = groups.first(where: { $0.contains(country) }) else { return nil }
		self.language = language
		stems = try rules.texts("languages.\(language).written_\(group[0])").map { pair in
			let sides = pair.split(separator: " ")
			guard sides.count == 2 else { throw KeyboardDataError("context.toml: « \(pair) »") }
			let isAnywhere = sides[0].first == Region.anywhere
			return Stem(from: String(sides[0].dropFirst(isAnywhere ? 1 : 0)), to: String(sides[1]), isAnywhere: isAnywhere)
		}
		endings = Set(try rules.texts("languages.\(language).written_endings") + [""])
	}

	/// A word of the dictionary as this country writes it.
	func write(_ word: String, _ letters: Letters) -> String {
		let typed = Units(word.utf16)
		guard let lower = letters.toLower(typed).map({ String(decoding: $0, as: UTF16.self) }) else { return word }
		func shaped(_ text: String) -> String {
			String(decoding: letters.write(Units(text.utf16), letters.shape(typed)), as: UTF16.self)
		}
		for stem in stems {
			if stem.isAnywhere {
				if lower.contains(stem.from) { return shaped(lower.replacing(stem.from, with: stem.to)) }
			} else if lower.hasPrefix(stem.from) {
				let end = String(lower.dropFirst(stem.from.count))
				if endings.contains(end) { return shaped(stem.to + end) }
			}
		}
		return word
	}
}
