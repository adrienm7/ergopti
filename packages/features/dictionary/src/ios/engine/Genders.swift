// packages/features/dictionary/src/ios/engine/Genders.swift

/// The form a noun asks of the word before it, by its gender and number (Genders.java): « die schönen Frau » is « die
/// schöne Frau », « ein schönes Tag » is « ein schöner Tag », « de huis » is « het huis ». The classes of the nouns are
/// the @nouns section of context.txt (word-nouns.cjs), the rules the noun_endings and noun_articles lines of
/// context.toml; a noun of no class, or of two that ask for different forms, leaves the word as it is.
struct Genders {
	/// A rule: after « die », before a noun of class f, an adjective ends in « e ».
	private struct Rule {
		let word: Units
		let nounClass: Units
		let result: Units

		init(_ line: String) throws {
			let parts = line.split(separator: " ").map { Units($0.utf16) }
			guard parts.count == 3 else { throw WordDataError("a noun rule is three words: \(line)") }
			(word, nounClass, result) = (parts[0], parts[1], parts[2])
		}
	}

	/// What a language says of its nouns.
	private struct Language {
		/// The words before an adjective, the class of the noun after it and the ending it asks for.
		let endings: [Rule]
		/// The article typed, the class of the noun after it and the article it asks for.
		let articles: [Rule]
		/// The endings an adjective takes: a word whose stem lacks one is no adjective (« die haben »).
		let forms: [Units]
		/// The words that take their own ending, whatever the noun: « die deine Freunde » is a question.
		let left: Set<Units>

		init(_ rules: Rules, _ prefix: String) throws {
			endings = try rules.texts(prefix + "noun_endings").map(Rule.init)
			articles = try rules.texts(prefix + "noun_articles").map(Rule.init)
			forms = try rules.texts(prefix + "noun_forms").map { Units($0.utf16) }
			left = Set(try rules.texts(prefix + "noun_left").map { Units($0.utf16) })
		}
	}

	private let languages: [String: Language]
	/// The letters a stem keeps at least.
	private let stem: Int

	init(_ rules: Rules, _ vocabularies: [Vocabulary]) throws {
		stem = try rules.number("correction.min_stem")
		var languages: [String: Language] = [:]
		for vocabulary in vocabularies {
			let language = try Language(rules, "languages.\(vocabulary.language).")
			let all = language.endings + language.articles
			// A rule of a class its nouns lack would never apply: the data and the rules are of two versions.
			if let rule = all.first(where: { !vocabulary.hasNounClass($0.nounClass) }) {
				throw WordDataError("\(vocabulary.language): no noun of class « \(String(decoding: rule.nounClass, as: UTF16.self)) »")
			}
			if !all.isEmpty { languages[vocabulary.language] = language }
		}
		self.languages = languages
	}

	/// The form the next word asks of the typed one, or nil when it agrees, nothing is known or two forms could be meant.
	/// - Parameters:
	///   - typed: The word, in lower case.
	///   - next: The word after it, in lower case.
	func agreeing(_ vocabulary: Vocabulary, _ context: Context, _ typed: Units, next: Units) -> Conjugations.Agreement? {
		guard let language = languages[vocabulary.language], let noun = vocabulary.place(of: next),
			vocabulary.isNoun(noun)
		else { return nil }
		if let rule = language.articles.first(where: { $0.word == typed && vocabulary.isNoun(noun, $0.nounClass) }) {
			return agreement(vocabulary, rule.result)
		}
		return adjective(language, vocabulary, context, typed, noun)
	}

	/// The ending the noun asks of an adjective between it and its article.
	private func adjective(
		_ language: Language, _ vocabulary: Vocabulary, _ context: Context, _ typed: Units, _ noun: Int
	) -> Conjugations.Agreement? {
		// « Studenten, die schriftliche Aufgaben mögen »: after a comma or a noun, « die » starts what tells of it.
		guard context.first != Context.break, !isNoun(vocabulary, context.first), !language.left.contains(typed),
			!isNoun(vocabulary, typed)
		else { return nil }
		var ending: Units?
		for rule in language.endings where rule.word == context.second && typed.suffix(rule.result.count).elementsEqual(rule.result) {
			if rule.result.count > ending?.count ?? -1 { ending = rule.result }
		}
		guard let ending, typed.count - ending.count >= stem else { return nil }
		let start = Units(typed.dropLast(ending.count))
		guard language.forms.allSatisfy({ vocabulary.place(of: start + $0) != nil }) else { return nil }
		var asked: Units?
		for rule in language.endings where rule.word == context.second && vocabulary.isNoun(noun, rule.nounClass) {
			if let asked, asked != rule.result { return nil }
			asked = rule.result
		}
		guard let asked, asked != ending else { return nil }
		return agreement(vocabulary, start + asked)
	}

	private func isNoun(_ vocabulary: Vocabulary, _ word: Units) -> Bool {
		vocabulary.place(of: word).map { vocabulary.isNoun($0) } ?? false
	}

	private func agreement(_ vocabulary: Vocabulary, _ form: Units) -> Conjugations.Agreement? {
		vocabulary.place(of: form) == nil ? nil : Conjugations.Agreement(form: form, reason: .gender, isSure: false)
	}
}
