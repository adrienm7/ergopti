// packages/features/dictionary/src/ios/engine/Conjugations.swift

/// The verb right after its subject takes the person of that subject (Conjugations.java): « tu a fait » is « tu as
/// fait », « he go » is « he goes ». The rules are the conjugation_ lines of a language in context.toml; a language
/// without them is left alone. Only a sure answer is given: no subject, two forms that could be meant, or a question
/// that puts the subject after its verb, and there is none. A line may hold a second mood, which some words call for:
/// « il faut que tu fais » is « il faut que tu fasses ».
struct Conjugations {
	/// A person a line of forms leaves alone.
	private static let none = "*"
	/// No ending at all.
	private static let bare = Units("-".utf16)
	/// Before a form that is told only: it is never written for another one.
	private static let told: Character = "?"
	/// Before what the stem of a line of endings must end with: « ~s|sh ».
	private static let stem: Character = "~"
	/// Between the forms that are all right for one person, the first one written for a wrong one.
	private static let either: Character = "|"
	/// Between the forms of one mood and those of the other.
	private static let moods = "/"

	/// Which moods may stand somewhere.
	private struct Moods: OptionSet {
		let rawValue: Int
		static let first = Moods(rawValue: 1)
		static let second = Moods(rawValue: 2)
		static let each: [Moods] = [.first, .second]
		static let either: Moods = [.first, .second]
	}

	/// How sure a form is, from what tells it: each has its margin in context.toml.
	enum Reason {
		/// A pronoun; a pronoun that opens its clause, right before; a noun; words that call for a mood; the gender of the
		/// noun after (Genders).
		case conjugated, opened, noun, called, gender
	}

	/// The form a verb should have had.
	struct Agreement {
		let form: Units
		let reason: Reason
		/// Whether nothing else can be meant: « il faut que tu fais », « je pense que tu a ».
		let isSure: Bool
		/// Whether a pronoun asks it of a form that only verbs have: « il ai », but not « she aid » nor « une fois parent ».
		let isFirm: Bool
	}

	/// The forms one person may take, as a line of context.toml writes them.
	private struct Slot {
		let forms: [Units]
		/// Whether a wrong form is written so for this person.
		let written: Bool

		init(_ text: Substring) {
			let none = text == Conjugations.none
			written = !none && text.first != Conjugations.told
			let forms = written ? text : text.dropFirst()
			self.forms = none ? [] : forms.split(separator: Conjugations.either).map { Units($0.utf16) }
		}
	}

	/// One verb, or the endings of many: what the verb itself ends with (nil for any) or what its stem ends with, then
	/// a slot per person, for each mood.
	private struct Line {
		let lemma: Units?
		let stems: [Units]?
		/// One list for each mood, the second one empty when the line has none.
		let moods: [[Slot]]

		init(_ text: String, isEndings: Bool, persons: Int) throws {
			let parts = text.split(separator: " ")
			let head = parts[0]
			let isStem = isEndings && head.first == Conjugations.stem
			lemma = isEndings && !isStem && head != Conjugations.none ? Units(head.utf16) : nil
			stems = isStem ? head.dropFirst().split(separator: Conjugations.either).map { Units($0.utf16) } : nil
			let cut = parts.firstIndex { $0 == Conjugations.moods } ?? parts.count
			let slots = parts[..<cut].dropFirst(isEndings ? 1 : 0).map(Slot.init)
			let second = parts[cut...].dropFirst().map(Slot.init)
			guard slots.count == persons, second.count == persons || cut == parts.count else {
				throw WordDataError("conjugation « \(text) »: one form for each of \(persons) persons")
			}
			moods = [slots, second]
		}

		/// Every form, in order.
		var forms: some Sequence<Units> { moods.joined().flatMap { $0.forms } }
	}

	/// What a language says of its verbs.
	private struct Language {
		let persons: [[Units]]
		let openers, opensAfter, objectAfter, notAfter, between, kept, keptApart, inverted, moods: [Units]
		let vowels: [[UInt8]]
		/// A word that loses its vowel before one, and what it is then.
		let elided: [Units: Units]
		/// What calls for the second mood.
		let second: Set<Units>
		/// The lines of whole verbs that hold each form.
		let verbs: [Units: [Line]]
		let endings: [Line]

		init(_ rules: Rules, _ prefix: String) throws {
			func words(_ name: String) throws -> [Units] { try rules.texts(prefix + name).map { Units($0.utf16) } }
			persons = try rules.texts(prefix + "persons").map { $0.split(separator: " ").map { Units($0.utf16) } }
			openers = try words("openers")
			opensAfter = try words("opens_after")
			objectAfter = try words("object_after")
			second = Set(try words("second_after"))
			notAfter = try words("not_after")
			between = try words("between")
			kept = try words("kept")
			keptApart = try words("kept_apart")
			inverted = try words("inverted")
			moods = try words("moods_after")
			vowels = try rules.texts(prefix + "vowels").map { Array($0.utf8) }
			var elided: [Units: Units] = [:]
			for pair in try rules.texts(prefix + "elided") {
				let two = pair.split(separator: " ")
				elided[Units(two[0].utf16)] = Units(two[1].utf16)
			}
			self.elided = elided
			let count = persons.count
			verbs = try rules.texts(prefix + "verbs").reduce(into: [:]) { verbs, text in
				let line = try Line(text, isEndings: false, persons: count)
				for form in Set(line.forms) { verbs[form, default: []].append(line) }
			}
			endings = try rules.texts(prefix + "endings").map { try Line($0, isEndings: true, persons: count) }
		}

		func person(of word: Units) -> Int? { persons.firstIndex { $0.contains(word) } }
	}

	private let languages: [String: Language]
	private let letters: Letters
	/// The letters a stem keeps at least.
	private let stem: Int
	/// How many words back a subject is looked for.
	private let reach: Int
	private let nouns: Subjects
	private let homophones: Homophones

	init(
		_ rules: Rules, _ vocabularies: [Vocabulary], _ letters: Letters, _ nouns: Subjects, _ homophones: Homophones
	) throws {
		self.nouns = nouns
		self.homophones = homophones
		self.letters = letters
		stem = try rules.number("correction.min_stem")
		reach = try rules.number("correction.subject_reach")
		var languages: [String: Language] = [:]
		for vocabulary in vocabularies {
			let prefix = "languages.\(vocabulary.language).conjugation_"
			if try !rules.texts(prefix + "persons").isEmpty { languages[vocabulary.language] = try Language(rules, prefix) }
		}
		self.languages = languages
	}

	private static func ends(_ word: Units, _ ending: Units) -> Bool {
		word.count >= ending.count && word.suffix(ending.count).elementsEqual(ending)
	}

	/// The letters of an ending, none for `bare`.
	private static func letters(of form: Units) -> Units { form == bare ? [] : form }

	/// The form of the typed verb that agrees with its subject, or nil when it agrees already or nothing is sure.
	/// - Parameters:
	///   - typed: The word, in lower case.
	///   - next: The word after it, as `WordEngine.correct` is told it.
	func agreeing(_ vocabulary: Vocabulary, _ context: Context, _ typed: Units, next: Units?) -> Agreement? {
		if case .wrong(let agreement) = judge(vocabulary, context, typed, next) { return agreement }
		return nil
	}

	/// Whether the typed word is the form of a verb its subject asks for: « que je voie ».
	func agrees(_ vocabulary: Vocabulary, _ context: Context, _ typed: Units, next: Units?) -> Bool {
		switch judge(vocabulary, context, typed, next) {
		case .right, .settled: return true
		case .unknown, .wrong: return false
		}
	}

	/// Whether only the second mood explains the typed word, and it is right there: « il faut que je voie » is no « vois ».
	func isSettled(_ vocabulary: Vocabulary, _ context: Context, _ typed: Units, next: Units?) -> Bool {
		if case .settled = judge(vocabulary, context, typed, next) { return true }
		return false
	}

	/// Whether a word may stand between a subject and its verb: « je les mange ».
	func isBetween(_ vocabulary: Vocabulary, _ word: Units) -> Bool {
		languages[vocabulary.language]?.between.contains(word) ?? false
	}

	/// The other forms of a verb, of every person and mood the lines know.
	func others(_ vocabulary: Vocabulary, _ word: Units) -> Set<Units> {
		guard let language = languages[vocabulary.language] else { return [] }
		var found: Set<Units> = []
		if let whole = language.verbs[word] {
			for line in whole { found.formUnion(line.forms) }
		} else {
			for line in language.endings {
				guard let lemma = line.lemma else { continue }
				for (_, start) in endings(line, word) where vocabulary.place(of: start + lemma) != nil {
					found.insert(start + lemma)
					found.formUnion(line.forms.map { start + Conjugations.letters(of: $0) })
				}
			}
		}
		return found.filter { $0 != word && vocabulary.place(of: $0) != nil }
	}

	/// What the rules say of a verb.
	private enum Verdict {
		case unknown, right, settled
		case wrong(Agreement)
	}

	private func judge(_ vocabulary: Vocabulary, _ context: Context, _ typed: Units, _ next: Units?) -> Verdict {
		guard let language = languages[vocabulary.language], !language.kept.contains(typed),
			!language.between.contains(typed)
		else { return .unknown }
		// « a-t-il », « as-tu »: the subject comes after its verb.
		if let next, language.inverted.contains(next) { return .unknown }
		guard let (at, person) = subject(language, vocabulary, context), at == 0 || !language.keptApart.contains(typed)
		else { return .unknown }
		let subject = context.back(at)
		let older = context.back(at + 1)
		let isNoun = language.person(of: subject) == nil
		var before = at + 1
		if isNoun { while nouns.pronoun(vocabulary, context, at: before - 1) != nil { before += 1 } }
		let mood = moodAfter(language, vocabulary, context, at: before)
		var found = forms(language, vocabulary, person, mood, typed)
		let isOpened = language.openers.contains(subject)
		// « ce que nous dit la voisine »: « nous » may be no subject there, so the form of another person is right.
		if !found.agrees, mood != .second, isOpened, language.objectAfter.contains(older), isOther(language, vocabulary, typed) {
			return .unknown
		}
		// « vous manger », « vous mangé »: no form of a verb, but one that sounds like it is right.
		let isHeard = isOpened && !found.isHeld
		if isHeard {
			for other in homophones.endings(vocabulary, typed) where forms(language, vocabulary, person, mood, other).agrees {
				found.words.insert(other)
			}
		}
		// « yo esta aquí » is « estoy »: the endings read « esta » as « estar », and make it « esto », a word but no form
		// of that verb; with its accent left out, « esta » is « está », whose own line tells the person.
		if !found.agrees, found.isHeld, language.verbs[typed] == nil, !found.words.contains(where: { language.verbs[$0] != nil }) {
			let accented = accentedForms(language, vocabulary, person, mood, typed)
			if !accented.isEmpty { found.words = accented }
		}
		if !isElidedRight(language, context.second, typed), isCut(language, typed) { return .unknown }
		if found.agrees {
			let isSecond = mood == .second || (mood == .either && !forms(language, vocabulary, person, .first, typed).agrees)
			return isSecond ? .settled : found.isRight ? .right : .unknown
		}
		let known = found.words.filter { vocabulary.place(of: $0) != nil }
		guard known.count == 1, let form = known.first, isElidedRight(language, context.second, form) else { return .unknown }
		let opens = older == Context.start || language.opensAfter.contains(older)
		let isSure = mood == .second || (at == 0 && opens && !isNoun && !isHeard && found.isWritten)
		let reason: Reason = mood == .second ? .called : isNoun ? .noun : isSure || isHeard ? .opened : .conjugated
		return .wrong(Agreement(form: form, reason: reason, isSure: isSure, isFirm: isSure || (!isNoun && !isHeard && found.isWritten)))
	}

	/// How many words before the typed one its subject is, 0 for the previous one, and its person.
	private func subject(_ language: Language, _ vocabulary: Vocabulary, _ context: Context) -> (at: Int, person: Int)? {
		// « les gars en joue » holds no verb, « les gars se joue » does.
		var isNounNear = true
		for at in 0..<reach {
			let word = context.back(at)
			if let person = language.person(of: word), isSubject(language, vocabulary, word, context.back(at + 1), context.back(at + 2)) {
				return (at, person)
			}
			if language.between.contains(word) {
				isNounNear = isNounNear && nouns.isBetween(vocabulary, word)
				continue
			}
			guard isNounNear, let pronoun = nouns.pronoun(vocabulary, context, at: at) else { return nil }
			return language.person(of: pronoun).map { (at, $0) }
		}
		return nil
	}

	/// Which moods may follow the words that end at a place: « il faut que » calls for the second one.
	private func moodAfter(_ language: Language, _ vocabulary: Vocabulary, _ context: Context, at: Int) -> Moods {
		let word = context.back(at)
		if word.isEmpty { return .first }
		if !language.second.isEmpty, nouns.names(vocabulary, context, at: at).contains(where: language.second.contains) {
			return .second
		}
		return language.moods.contains(word) ? .either : .first
	}

	/// The forms the lines give for a person, the typed one being another person's.
	private struct Forms {
		var words: Set<Units> = []
		/// Whether the typed form is right for this person.
		var agrees = false
		/// Whether it is one the lines write there: « I likes » ends like no other person's verb, and is none of « I ».
		var isRight = false
		/// Whether the typed one is a form of a verb.
		var isHeld = false
		/// Whether the lines write it for some person: « she id » is a word that any ending fits.
		var isWritten = false
	}

	/// The forms for a person: those of whole verbs, else those of the endings.
	private func forms(
		_ language: Language, _ vocabulary: Vocabulary, _ person: Int, _ mood: Moods, _ typed: Units
	) -> Forms {
		var found = Forms()
		for line in language.verbs[typed] ?? [] { add(line, person, mood, typed, [], to: &found) }
		if found.isHeld { return found }
		for line in language.endings {
			for (end, start) in endings(line, typed) {
				if let lemma = line.lemma, vocabulary.place(of: start + lemma) == nil { continue }
				if let stems = line.stems, !stems.contains(where: { Conjugations.ends(start, $0) }) { continue }
				add(line, person, mood, end, start, to: &found)
			}
		}
		return found
	}

	/// The endings of a line a word ends with, its stem long enough, each with what stands before it.
	private func endings(_ line: Line, _ word: Units) -> [(end: Units, start: Units)] {
		line.forms.compactMap { form in
			let end = Conjugations.letters(of: form)
			return Conjugations.ends(word, end) && word.count - end.count >= stem ? (end, Units(word.dropLast(end.count))) : nil
		}
	}

	/// Adds the form of a line for a person when the typed one is another person's.
	/// - Parameters:
	///   - typed: The form, or the ending, the user wrote.
	///   - start: What stands before the ending, nothing for a whole verb.
	private func add(
		_ line: Line, _ person: Int, _ mood: Moods, _ typed: Units, _ start: Units, to found: inout Forms
	) {
		let bare = typed.isEmpty ? Conjugations.bare : typed
		let moods = zip(Moods.each, line.moods)
		// The first mood is what a hand writes for the second one, never the other way round.
		let known = moods.filter { mood.contains($0.0) || mood == .second }.flatMap { $0.1.filter { $0.forms.contains(bare) } }
		if known.isEmpty { return }
		if known.contains(where: \.written) { found.isWritten = true }
		found.isHeld = true
		for (one, slots) in moods where mood.contains(one) && !slots.isEmpty {
			let own = slots[person]
			if own.forms.contains(bare) {
				found.agrees = true
				if own.written { found.isRight = true }
			} else if own.written, isMeant(slots, mood, bare, own) {
				found.words.insert(start + Conjugations.letters(of: own.forms[0]))
			}
		}
	}

	/// Where both moods may stand, the typed form tells its own, or starts like the other one: « qu’elle ai ».
	private func isMeant(_ slots: [Slot], _ mood: Moods, _ typed: Units, _ slot: Slot) -> Bool {
		mood != .either || (typed.count >= stem && slot.forms[0].starts(with: typed)) || slots.contains { $0.forms.contains(typed) }
	}

	/// The forms for a person on the lines of the verbs that differ from the typed word by their accents only; « wir
	/// ware » is « waren », that the endings make, so a form of a verb's own line among those of the endings keeps them.
	private func accentedForms(
		_ language: Language, _ vocabulary: Vocabulary, _ person: Int, _ mood: Moods, _ typed: Units
	) -> Set<Units> {
		var forms: Set<Units> = []
		for i in vocabulary.folds(equalTo: letters.fold(typed)) {
			let other = vocabulary.word(vocabulary.placeAtFold(i))
			// « ich wüssten » is no « wussten »: an accent typed is meant.
			guard other != typed, let whole = language.verbs[other], letters.keepsAccents(typed, other) else { continue }
			var found = Forms()
			for line in whole { add(line, person, mood, other, [], to: &found) }
			// « lui e » is « è », that the accent alone writes.
			if !found.agrees { forms.formUnion(found.words) }
		}
		return forms
	}

	/// Whether a word is the form some person other than the openers asks for.
	private func isOther(_ language: Language, _ vocabulary: Vocabulary, _ typed: Units) -> Bool {
		language.persons.indices.contains { person in
			!language.persons[person].allSatisfy(language.openers.contains)
				&& forms(language, vocabulary, person, .first, typed).agrees
		}
	}

	/// Whether a word is the subject of what follows it, after these two words (`Context.start` at the start, empty
	/// when unknown): « tú » is not in « más que tú puede ».
	private func isSubject(
		_ language: Language, _ vocabulary: Vocabulary, _ word: Units, _ before: Units, _ further: Units
	) -> Bool {
		if language.openers.contains(word) { return before == Context.start || language.opensAfter.contains(before) }
		return before.isEmpty
			|| (!language.notAfter.contains(before)
				&& !language.notAfter.contains(further + [Subjects.joined] + before)
				&& !isVerb(language, vocabulary, before))
	}

	/// Whether a word is a form of a verb the lines know: « vas » in « vas-tu », « parles » in « parles-tu ».
	private func isVerb(_ language: Language, _ vocabulary: Vocabulary, _ word: Units) -> Bool {
		if language.verbs[word] != nil { return true }
		return language.endings.contains { line in
			guard let lemma = line.lemma else { return false }
			return endings(line, word).contains { vocabulary.place(of: $0.start + lemma) != nil }
		}
	}

	/// « je es » is no form for another one: « je les » lost its first letter.
	private func isCut(_ language: Language, _ typed: Units) -> Bool {
		language.between.contains { $0.count == typed.count + 1 && Conjugations.ends($0, typed) }
	}

	/// « je » and « ne » stand before no vowel, « j’ » and « n’ » before nothing else.
	private func isElidedRight(_ language: Language, _ word: Units, _ form: Units) -> Bool {
		let isVowel = language.vowels.contains(letters.fold(Units(form.prefix(1))))
		if language.elided[word] != nil { return !isVowel }
		return !language.elided.values.contains(word) || isVowel
	}
}
