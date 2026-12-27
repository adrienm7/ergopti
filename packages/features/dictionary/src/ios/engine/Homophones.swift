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
	/// The groups of words that allow some endings alone: the verbs that help another one, and « tu », « ils », « des ».
	enum Binding: String, CaseIterable {
		case bound, agreed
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
	/// Joins two words that bind together: « elle_est ».
	private static let pair: UInt16 = 0x5F
	private static let plurals = ["s", "x"].map { Units($0.utf16) }
	/// How a set writes an ending of no letter; alone in its list, that of a plural is one too many.
	private static let none = Units("-".utf16)
	/// The letters a word keeps when its ending changes.
	private let stem: Int

	init(_ rules: Rules, _ languages: [Vocabulary]) throws {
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
		var bonds: [Binding: [String: [Bond]]] = [:]
		for group in Binding.allCases {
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
		articles = try sets("articles").mapValues { $0.flatMap { $0 } }
	}

	/// The words of a vocabulary that the language names as mixed up with this one: « sa » and « ça ».
	func mixed(_ vocabulary: Vocabulary, _ word: Units) -> Set<Units> {
		others(words[vocabulary.language]!.filter { $0.contains(word) }.joined(), vocabulary, word)
	}

	/// The words of a vocabulary that sound like this one, but for an ending nobody hears.
	func endings(_ vocabulary: Vocabulary, _ word: Units) -> Set<Units> {
		ending(endings, vocabulary, word).subtracting(chosen(vocabulary, word))
	}

	/// Those that differ by an ending only who writes can choose.
	func chosen(_ vocabulary: Vocabulary, _ word: Units) -> Set<Units> { ending(chosen, vocabulary, word) }

	/// The words that sound like this one with the only ending the word before allows: « vous avez manger » is « mangé ».
	func after(_ context: Context, _ group: Binding, _ vocabulary: Vocabulary, _ word: Units) -> Set<Units> {
		let small = between[vocabulary.language]!
		// « on les dé… »: a word that stands between them is not the bound one.
		if small.contains(word) { return [] }
		let isParted = small.contains(context.second)
		var binder = isParted ? context.first : context.second
		var older = isParted ? context.third : context.first
		if isArticle(context, vocabulary) { (binder, older) = (context.second, []) }
		let bound = bonds[.bound]![vocabulary.language]!
		if subjects[vocabulary.language]!.contains(context.second), names(bound, context.first) {
			if group == .agreed { return [] }
			binder = context.first
		}
		// « elle est parti » tells more than « est » alone, gender too.
		let pair = older + [Homophones.pair] + binder
		if group == .agreed, names(bound, pair) { return [] }
		let isPair = names(bonds[group]![vocabulary.language]!, pair)
		let alike = endings(vocabulary, word).union(isPair ? chosen(vocabulary, word) : [])
		func ends(_ word: Units, _ endings: [Units]) -> Bool { endings.contains { word.suffix($0.count).elementsEqual($0) } }
		var found: Set<Units> = []
		for bond in bonds[group]![vocabulary.language]! where bond.words.contains(isPair ? pair : binder) {
			if bond.endings.contains([]) {
				// « un chiens »: the ending is one too many, and nothing takes its place.
				guard ends(word, Homophones.plurals) else { continue }
				found.formUnion(alike.filter { word.starts(with: $0) && !ends($0, Homophones.plurals) })
			} else if !ends(word, bond.endings) {
				found.formUnion(alike.filter { ends($0, bond.endings) })
			}
		}
		return found
	}

	/// Whether the word before is « les » before a noun, and not after a subject: « je les mange ».
	private func isArticle(_ context: Context, _ vocabulary: Vocabulary) -> Bool {
		articles[vocabulary.language]!.contains(context.second)
			&& !between[vocabulary.language]!.contains(context.first) && !subjects[vocabulary.language]!.contains(context.first)
	}

	private func names(_ bonds: [Bond], _ word: Units) -> Bool { bonds.contains { $0.words.contains(word) } }

	private func ending(_ sets: [String: [[Units]]], _ vocabulary: Vocabulary, _ word: Units) -> Set<Units> {
		var found: Set<Units> = []
		for set in sets[vocabulary.language]! {
			for end in set where word.count - end.count >= stem && word.suffix(end.count).elementsEqual(end) {
				for other in set { found.insert(word.dropLast(end.count) + other) }
			}
		}
		return others(found, vocabulary, word)
	}

	private func others(_ found: some Sequence<Units>, _ vocabulary: Vocabulary, _ word: Units) -> Set<Units> {
		Set(found.filter { $0 != word && vocabulary.place(of: $0) != nil })
	}
}
