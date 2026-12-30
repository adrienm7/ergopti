// packages/features/dictionary/src/ios/engine/Subjects.swift

/// The noun that is the subject of what follows it, read as the pronoun that stands for it (Subjects.java): after « la
/// voiture » the rules of « elle » apply, after « les enfants » those of a plural. The rules are the noun_subjects lines
/// of a language in context.toml; a language without them has pronouns alone.
struct Subjects {
	/// Joins the words that tell something together: « elle_est ».
	private static let joined = Units("_".utf16)[0]
	/// After an article that tells something only before a consonant.
	private static let consonant = Units("+".utf16)[0]
	/// Before what is an ending in noun_genders: « -tion ».
	private static let ending = Units("-".utf16)[0]
	/// What noun_subjects calls a noun whose article tells no gender, alone and in the plural.
	private static let genderless = Units("@".utf16)
	private static let genderlessPlural = Units("@s".utf16)
	static let plurals = ["s", "x"].map { Units($0.utf16) }

	/// What a language says of its nouns.
	private struct Language {
		/// The pronoun each article makes of its noun.
		private(set) var pronouns: [Units: Units] = [:]
		/// The same before a noun that starts with no vowel: « mon père » is « il », « mon amie » is not.
		private(set) var beforeConsonant: [Units: Units] = [:]
		/// The pronouns, alone then in the plural, of a noun or of an ending that tells its gender by itself.
		private(set) var genders: [Units: (alone: Units, plural: Units)] = [:]
		private(set) var longestEnding = 0
		let vowels: Set<[UInt8]>
		/// What may stand before the article: elsewhere the noun may be no subject (« la mère des enfants est »).
		let after: Set<Units>
		/// The small words that may stand between a noun and its verb.
		let between: Set<Units>
		/// Nouns that tell no number: « la plupart sont ».
		let never: Set<Units>
		/// What parts a subject from its verb and tells nothing: « elle n’est ».
		let negations: Set<Units>

		init(_ rules: Rules, _ prefix: String) throws {
			func words(_ name: String) throws -> Set<Units> { Set(try rules.texts(prefix + name).map { Units($0.utf16) }) }
			vowels = Set(try rules.texts(prefix + "conjugation_vowels").map { Array($0.utf8) })
			after = try words("noun_subjects_after")
			between = try words("noun_subjects_between")
			never = try words("noun_subjects_not")
			negations = try words("negations")
			for line in try rules.sets(prefix + "noun_genders") {
				for word in line.dropFirst(2) {
					genders[word] = (line[0], line[1])
					if word[0] == Subjects.ending { longestEnding = max(longestEnding, word.count - 1) }
				}
			}
			for line in try rules.sets(prefix + "noun_subjects") {
				for article in line.dropFirst() {
					if article.last == Subjects.consonant {
						beforeConsonant[Units(article.dropLast())] = line[0]
					} else {
						pronouns[article] = line[0]
					}
				}
			}
		}

		/// The pronoun of a noun whose article tells no gender: what the noun tells by itself, or the same.
		func gendered(_ pronoun: Units?, _ noun: Units) -> Units? {
			let isPlural = pronoun == Subjects.genderlessPlural
			guard !genders.isEmpty, isPlural || pronoun == Subjects.genderless else { return pronoun }
			let one = isPlural && Subjects.isPlural(noun) ? Units(noun.dropLast()) : noun
			// « les cours » are no « cour ».
			var both = genders[noun] ?? genders[one]
			var size = min(longestEnding, one.count - 1)
			while both == nil, size > 0 {
				both = genders[[Subjects.ending] + one.suffix(size)]
				size -= 1
			}
			guard let found = both else { return pronoun }
			return isPlural ? found.plural : found.alone
		}

		/// Whether a word may be a noun: « ce que » holds none.
		func isNoun(_ word: Units) -> Bool {
			!word.isEmpty && word.last != Letters.apostrophe && !never.contains(word) && !after.contains(word)
				&& pronouns[word] == nil
		}
	}

	private let languages: [String: Language]
	private let letters: Letters
	/// The most words the name of a subject holds.
	private let longest: Int

	init(_ rules: Rules, _ vocabularies: [Vocabulary], _ letters: Letters) throws {
		self.letters = letters
		longest = try rules.number("correction.subject_words")
		languages = try vocabularies.reduce(into: [:]) {
			$0[$1.language] = try Language(rules, "languages.\($1.language).")
		}
	}

	private static func isPlural(_ word: Units) -> Bool { plurals.contains { word.suffix($0.count).elementsEqual($0) } }

	/// The pronoun that stands for a noun and its article, or nil when these words are no subject.
	/// - Parameter at: How many words before the typed one the noun is, 0 for the previous one.
	func pronoun(_ vocabulary: Vocabulary, _ context: Context, at: Int) -> Units? {
		let language = languages[vocabulary.language]!
		let noun = context.back(at)
		guard !language.pronouns.isEmpty, language.isNoun(noun) else { return nil }
		let article = context.back(at + 1)
		var pronoun = language.pronouns[article]
		if let apart = language.beforeConsonant[article], !language.vowels.contains(letters.fold(Units(noun.prefix(1)))) {
			pronoun = apart
		}
		var before = at + 2
		// « les petites voitures »: what stands between them agrees with the noun.
		if pronoun == nil, Subjects.isPlural(noun), Subjects.isPlural(article) {
			pronoun = language.pronouns[context.back(at + 2)]
			before += 1
		}
		let opening = context.back(before)
		return opening == Context.start || language.after.contains(opening) ? language.gendered(pronoun, noun) : nil
	}

	/// Whether the two words before are an article and its noun, in the plural: « des voitures ».
	func isPluralGroup(_ vocabulary: Vocabulary, _ context: Context) -> Bool {
		let language = languages[vocabulary.language]!
		return language.isNoun(context.second) && Subjects.isPlural(context.second) && Subjects.isPlural(context.first)
			&& language.pronouns[context.first] != nil
	}

	/// Whether a small word may stand between a noun and its verb: « les gens se parlent ».
	func isBetween(_ vocabulary: Vocabulary, _ word: Units) -> Bool { languages[vocabulary.language]!.between.contains(word) }

	/// The words that end at a place as names of context.toml, the longest last: « est », « elle_est ». A noun is its
	/// pronoun, and a negation is left out.
	func names(_ vocabulary: Vocabulary, _ context: Context, at: Int) -> [Units] {
		let negations = languages[vocabulary.language]!.negations
		var names = [context.back(at)]
		var i = at + 1
		while names.count < longest {
			let word = context.back(i)
			if word.isEmpty { break }
			if !negations.contains(word) {
				let pronoun = self.pronoun(vocabulary, context, at: i)
				names.append((pronoun ?? word) + [Subjects.joined] + names[names.count - 1])
				if pronoun != nil || word == Context.start || word == Context.break { break }
			}
			i += 1
		}
		return names
	}
}
