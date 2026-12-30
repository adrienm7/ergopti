// packages/features/dictionary/src/ios/engine/Homophones.swift

/// The words that sound the same in a language: « tu peu » is « tu peux », « il
/// a manger » is « il a mangé ». The hand types one for the other without a slip,
/// so the words around tell them apart with less proof than two unlike ones.
struct Homophones {
	/// For each language, sets of whole words, then sets of endings that sound the same.
	private let words: [String: [[Units]]]
	private let endings: [String: [[Units]]]
	/// The endings only who writes can choose: « je suis arrivé », « je suis arrivée ».
	private let chosen: [String: [[Units]]]
	/// The endings that tell the gender and the number, between which the words before may choose: « elles sont parties ».
	private let told: [String: [[Units]]]
	/// Endings that only a word before calls for, and that are no mistake elsewhere: « las casa », « mit einem neue ».
	private let agreedForms: [String: [[Units]]]
	/// The words that agree with nothing, though they could: « elle est fort jolie ».
	private let unchanged: [String: [Units]]
	/// The other endings that make another form of a word: « voiture », « voitures ».
	private let other: [String: [[Units]]]
	/// The groups of words that allow some endings alone: the verbs that help another one, and « tu », « ils », « des »;
	/// then what a subject and the verb that helps tell of the ending, gender too (« elle est partie »), and what an article
	/// asks of the word after its noun (« des voitures rouges »).
	enum Binding: String {
		case bound, agreed, told, grouped

		/// The rules it reads.
		fileprivate var source: Binding { self == .told ? .bound : self == .grouped ? .agreed : self }
	}

	/// The endings that alone may follow some words, « é » after « avez ».
	private struct Bond {
		let endings: [Units]
		let words: [Units]
	}

	/// For each group, by language.
	private let bonds: [Binding: [String: [Bond]]]
	/// What may stand between such a word and the one it binds.
	private let between: [String: [Units]]
	/// The subjects that a question puts after such a word: « as-tu mangé ».
	private let subjects: [String: [Units]]
	/// The articles that are pronouns too: « les voitures », « je les mange ».
	private let articles: [String: [Units]]
	/// The pronouns that stand between a subject and its verb.
	private let pronouns: [String: [Units]]
	/// The endings a participle takes from what was named before it, and after which words: « les photos que j’ai prises ».
	private let objectEndings: [String: [Units]]
	private let objectBy: [String: [Units]]
	private let objectNotAfter: [String: [Units]]
	/// How a set writes an ending of no letter; alone in its list, that of a plural is one too many.
	private static let none = Units("-".utf16)
	/// The letters a word keeps when its ending changes.
	private let stem: Int
	private let nouns: Subjects

	init(_ rules: Rules, _ languages: [Vocabulary], _ nouns: Subjects) throws {
		self.nouns = nouns
		/// « ["a à", "ces ses"] »: one text for each set; a dash is an ending of no letter.
		func sets(_ name: String) throws -> [String: [[Units]]] {
			Dictionary(uniqueKeysWithValues: try languages.map { vocabulary in
				let sets = try rules.sets("languages.\(vocabulary.language).\(name)")
				return (vocabulary.language, sets.map { $0.map { $0 == Homophones.none ? [] : $0 } })
			})
		}
		stem = try rules.number("correction.min_stem")
		words = try sets("homophones")
		endings = try sets("silent_endings")
		chosen = try sets("chosen_endings")
		told = try sets("told_endings")
		agreedForms = try sets("agreed_forms")
		other = try sets("other_endings")
		var bonds: [Binding: [String: [Bond]]] = [:]
		for group in [Binding.bound, .agreed] {
			let endings = try sets("\(group.rawValue)_endings")
			let words = try sets("\(group.rawValue)_by")
			bonds[group] = try Dictionary(uniqueKeysWithValues: endings.map { language, allowed in
				let binding = words[language]!
				guard allowed.count == binding.count else {
					throw WordDataError("languages.\(language).\(group.rawValue): as many endings as words")
				}
				return (language, zip(allowed, binding).map { Bond(endings: $0, words: $1) })
			})
		}
		self.bonds = bonds
		between = try sets("between").mapValues { $0.flatMap { $0 } }
		subjects = try sets("subjects").mapValues { $0.flatMap { $0 } }
		pronouns = try sets("conjugation_between").mapValues { $0.flatMap { $0 } }
		unchanged = try sets("told_not").mapValues { $0.flatMap { $0 } }
		objectEndings = try sets("object_endings").mapValues { $0.flatMap { $0 } }
		objectBy = try sets("object_by").mapValues { $0.flatMap { $0 } }
		objectNotAfter = try sets("object_not_after").mapValues { $0.flatMap { $0 } }
		articles = try sets("articles").mapValues { $0.flatMap { $0 } }
	}

	/// The words of a vocabulary that the language names as mixed up with this one: « sa » and « ça ».
	func mixed(_ vocabulary: Vocabulary, _ word: Units) -> Set<Units> {
		others(words[vocabulary.language]!.filter { $0.contains(word) }.joined(), vocabulary, word)
	}

	/// The words of a vocabulary that sound like this one, but for an ending nobody hears.
	func endings(_ vocabulary: Vocabulary, _ word: Units) -> Set<Units> {
		ending(endings, vocabulary, word, stem).subtracting(chosen(vocabulary, word))
	}

	/// Those that differ by an ending only who writes can choose.
	func chosen(_ vocabulary: Vocabulary, _ word: Units) -> Set<Units> { ending(chosen, vocabulary, word, stem) }

	/// The other forms of a word: its plural, its gender.
	func others(_ vocabulary: Vocabulary, _ word: Units) -> Set<Units> {
		ending(other, vocabulary, word, stem).union(ending(told, vocabulary, word, stem)).union(chosen(vocabulary, word))
	}

	/// Whether a participle agrees with what was named before its subject: « les photos que j’ai prises » is no « pris ».
	func agreesWithObject(_ vocabulary: Vocabulary, _ context: Context, _ word: Units) -> Bool {
		let language = vocabulary.language
		guard objectEndings[language]!.contains(where: { word.suffix($0.count).elementsEqual($0) }) else { return false }
		let names = nouns.names(vocabulary, context, at: 0)
		guard let at = names.indices.dropFirst().first(where: { objectBy[language]!.contains(names[$0]) }) else { return false }
		// « parce qu’on a fait »: these name nothing.
		return !objectNotAfter[language]!.contains(context.back(at + 1))
	}

	/// The words that sound like this one with the only ending the word before allows: « vous avez manger » is « mangé ».
	func after(_ context: Context, _ group: Binding, _ vocabulary: Vocabulary, _ word: Units) -> Set<Units> {
		// « on les dé… »: a word that stands between them is not the bound one.
		if between[vocabulary.language]!.contains(word) { return [] }
		if group == .told, unchanged[vocabulary.language]!.contains(word) { return [] }
		guard let binder = binder(context, group, vocabulary) else { return [] }
		let bonds = bonds[group.source]![vocabulary.language]!.filter { $0.words.contains(binder) }
		if bonds.isEmpty { return [] }
		// The gender and the number are told together, by endings that need not sound alike: « petit », « petite ». « née »
		// keeps one letter of its stem, but « que » is not « qu ».
		let alike =
			group == .told
			? toldOf(vocabulary, word).filter { $0.count > stem }
			: endings(vocabulary, word).union(ending(agreedForms, vocabulary, word, stem))
		func ends(_ word: Units, _ endings: [Units]) -> Bool { endings.contains { word.suffix($0.count).elementsEqual($0) } }
		var found: Set<Units> = []
		for bond in bonds {
			if bond.endings.contains([]) {
				// « un chiens »: the ending is one too many, and nothing takes its place.
				guard ends(word, Subjects.plurals) else { continue }
				found.formUnion(alike.filter { word.starts(with: $0) && !ends($0, Subjects.plurals) })
			} else if !ends(word, bond.endings) {
				found.formUnion(alike.filter { ends($0, bond.endings) && (group != .grouped || $0.starts(with: word)) })
			}
		}
		return found
	}

	/// The word that binds the next one, or the words that do together; nil when the group has nothing to say.
	private func binder(_ context: Context, _ group: Binding, _ vocabulary: Vocabulary) -> Units? {
		let bound = bonds[.bound]![vocabulary.language]!
		let isNear = isArticle(context, vocabulary)
		var at = !isNear && between[vocabulary.language]!.contains(context.second) ? 1 : 0
		if subjects[vocabulary.language]!.contains(context.second), names(bound, context.first) {
			if group.source == .agreed { return nil }
			at = 1
		}
		switch group {
		// « il est en mauvaise posture »: a pronoun stands before its verb, so this one is none.
		case .told where pronouns[vocabulary.language]!.contains(context.second): return nil
		// « des voitures rouge »: what the article asks of the noun, it asks of what follows the noun.
		case .grouped: return at == 0 && nouns.isPluralGroup(vocabulary, context) ? context.first : nil
		default: break
		}
		// « elle est parti » tells more than « est » alone, gender too: the most words named together say it.
		let names = isNear ? [] : nouns.names(vocabulary, context, at: at).dropFirst().reversed()
		for name in names {
			if group == .agreed, self.names(bound, name) { return nil }
			if self.names(bonds[group.source]![vocabulary.language]!, name) { return group == .bound ? nil : name }
		}
		return group == .told ? nil : context.back(at)
	}

	/// Whether the word before is « les » before a noun, and not after a subject: « je les mange ».
	private func isArticle(_ context: Context, _ vocabulary: Vocabulary) -> Bool {
		articles[vocabulary.language]!.contains(context.second)
			&& !between[vocabulary.language]!.contains(context.first) && !subjects[vocabulary.language]!.contains(context.first)
	}

	private func names(_ bonds: [Bond], _ word: Units) -> Bool { bonds.contains { $0.words.contains(word) } }

	private func ending(_ sets: [String: [[Units]]], _ vocabulary: Vocabulary, _ word: Units, _ least: Int) -> Set<Units> {
		ending(sets[vocabulary.language]!, vocabulary, word, least)
	}

	/// The other genders and numbers of a word, by the first line that gives one: « pris » is « prises », not « pries ».
	private func toldOf(_ vocabulary: Vocabulary, _ word: Units) -> Set<Units> {
		for set in told[vocabulary.language]! {
			let found = ending([set], vocabulary, word, 1)
			if !found.isEmpty { return found }
		}
		return []
	}

	private func ending(_ sets: [[Units]], _ vocabulary: Vocabulary, _ word: Units, _ least: Int) -> Set<Units> {
		var found: Set<Units> = []
		for set in sets {
			for end in set where word.count - end.count >= least && word.suffix(end.count).elementsEqual(end) {
				for other in set { found.insert(word.dropLast(end.count) + other) }
			}
		}
		return others(found, vocabulary, word)
	}

	private func others(_ found: some Sequence<Units>, _ vocabulary: Vocabulary, _ word: Units) -> Set<Units> {
		Set(found.filter { $0 != word && vocabulary.place(of: $0) != nil })
	}
}
