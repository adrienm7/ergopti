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
	/// How a set writes an ending of no letter.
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
