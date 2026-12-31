// packages/features/dictionary/src/ios/engine/Conjugations.swift

/// The verb right after its subject takes the person of that subject (Conjugations.java): « tu a fait » is « tu as
/// fait », « he go » is « he goes ». The rules are the conjugation_ lines of a language in context.toml; a language
/// without them is left alone. Only a sure answer is given: no subject, two forms that could be meant, or a question
/// that puts the subject after its verb, and there is none.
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

	/// The forms one person may take, as a line of context.toml writes them.
	private struct Slot {
		let forms: [Units]
		/// Whether a wrong form is written so for this person.
		let written: Bool
		/// Whether this person is left alone.
		let none: Bool

		init(_ text: Substring) {
			none = text == Conjugations.none
			written = !none && text.first != Conjugations.told
			let forms = written ? text : text.dropFirst()
			self.forms = none ? [] : forms.split(separator: Conjugations.either).map { Units($0.utf16) }
		}
	}

	/// One verb, or the endings of many: what the verb itself ends with (nil for any) or what its stem ends with, then
	/// a slot per person.
	private struct Line {
		let lemma: Units?
		let stems: [Units]?
		let slots: [Slot]

		init(_ text: String, isEndings: Bool, persons: Int) throws {
			let parts = text.split(separator: " ")
			let head = parts[0]
			let isStem = isEndings && head.first == Conjugations.stem
			lemma = isEndings && !isStem && head != Conjugations.none ? Units(head.utf16) : nil
			stems = isStem ? head.dropFirst().split(separator: Conjugations.either).map { Units($0.utf16) } : nil
			slots = parts.dropFirst(isEndings ? 1 : 0).map(Slot.init)
			guard slots.count == persons else {
				throw WordDataError("conjugation « \(text) »: one form for each of \(persons) persons")
			}
		}
	}

	/// What a language says of its verbs.
	private struct Language {
		let persons: [[Units]]
		let openers, notAfter, between, kept, inverted, moods: [Units]
		let vowels: [[UInt8]]
		/// A word that loses its vowel before one, and what it is then.
		let elided: [Units: Units]
		let verbs, endings: [Line]

		init(_ rules: Rules, _ prefix: String) throws {
			func words(_ name: String) throws -> [Units] { try rules.texts(prefix + name).map { Units($0.utf16) } }
			persons = try rules.texts(prefix + "persons").map { $0.split(separator: " ").map { Units($0.utf16) } }
			openers = try words("openers")
			notAfter = try words("not_after")
			between = try words("between")
			kept = try words("kept")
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
			verbs = try rules.texts(prefix + "verbs").map { try Line($0, isEndings: false, persons: count) }
			endings = try rules.texts(prefix + "endings").map { try Line($0, isEndings: true, persons: count) }
		}

		func person(of word: Units) -> Int? { persons.firstIndex { $0.contains(word) } }
	}

	private let languages: [String: Language]
	private let letters: Letters
	/// The letters a stem keeps at least.
	private let stem: Int

	init(_ rules: Rules, _ vocabularies: [Vocabulary], _ letters: Letters) throws {
		self.letters = letters
		stem = try rules.number("correction.min_stem")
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
	func agreeing(_ vocabulary: Vocabulary, _ context: Context, _ typed: Units, next: Units?) -> Units? {
		guard let language = languages[vocabulary.language], !language.kept.contains(typed),
			!language.between.contains(typed)
		else { return nil }
		// « a-t-il », « as-tu »: the subject comes after its verb.
		if let next, language.inverted.contains(next) { return nil }
		let back = [context.second, context.first, context.third]
		var person: Int?
		var before: Units?
		for at in back.indices {
			let word = back[at]
			// At the start of the text the word before is « », as at the start of a sentence; beyond the third, unknown.
			before = at + 1 < back.count ? (back[at + 1].isEmpty ? Context.start : back[at + 1]) : nil
			if let found = language.person(of: word), isSubject(language, vocabulary, word, before) {
				person = found
				break
			}
			if !language.between.contains(word) { return nil }
		}
		guard let person else { return nil }
		var found: [Units] = []
		var agrees = false
		/// Adds the form of a line for the person when the typed one is another person's; whether the line holds it.
		func forms(_ line: Line, _ typed: Units, _ start: Units) -> Bool {
			let bare = typed.isEmpty ? Conjugations.bare : typed
			let isHeld = line.slots.contains { $0.forms.contains(bare) }
			let own = line.slots[person]
			if !isHeld || own.none { return isHeld }
			if own.forms.contains(bare) {
				agrees = true
			} else if own.written {
				let form = start + Conjugations.letters(of: own.forms[0])
				if !found.contains(form) { found.append(form) }
			}
			return true
		}
		var isVerb = false
		// « qu’elle ait »: the lines of verbs hold one mood only.
		if before.map({ !language.moods.contains($0) }) ?? true {
			for line in language.verbs where forms(line, typed, []) { isVerb = true }
		}
		if !isVerb {
			for line in language.endings {
				for slot in line.slots {
					for form in slot.forms {
						let end = Conjugations.letters(of: form)
						guard Conjugations.ends(typed, end), typed.count - end.count >= stem else { continue }
						let start = Units(typed.dropLast(end.count))
						if let lemma = line.lemma, vocabulary.place(of: start + lemma) == nil { continue }
						if let stems = line.stems, !stems.contains(where: { Conjugations.ends(start, $0) }) { continue }
						_ = forms(line, end, start)
					}
				}
			}
		}
		if agrees { return nil }
		let known = found.filter { vocabulary.place(of: $0) != nil }
		guard known.count == 1 else { return nil }
		return isElidedRight(language, back[0], known[0]) ? known[0] : nil
	}

	/// Whether a word is the subject of what follows it, after this word (`Context.start` at the start, nil when unknown).
	private func isSubject(_ language: Language, _ vocabulary: Vocabulary, _ word: Units, _ before: Units?) -> Bool {
		if language.openers.contains(word) { return before == Context.start }
		guard let before else { return true }
		return !language.notAfter.contains(before) && !isVerb(language, vocabulary, before)
	}

	/// Whether a word is a form of a verb the lines know: « vas » in « vas-tu », « parles » in « parles-tu ».
	private func isVerb(_ language: Language, _ vocabulary: Vocabulary, _ word: Units) -> Bool {
		if language.verbs.contains(where: { $0.slots.contains { $0.forms.contains(word) } }) { return true }
		for line in language.endings {
			guard let lemma = line.lemma else { continue }
			for slot in line.slots {
				for form in slot.forms {
					let end = Conjugations.letters(of: form)
					if Conjugations.ends(word, end), word.count - end.count >= stem,
						vocabulary.place(of: Units(word.dropLast(end.count)) + lemma) != nil {
						return true
					}
				}
			}
		}
		return false
	}

	/// « je » and « ne » stand before no vowel, « j’ » and « n’ » before nothing else.
	private func isElidedRight(_ language: Language, _ word: Units, _ form: Units) -> Bool {
		let isVowel = language.vowels.contains(letters.fold(Units(form.prefix(1))))
		if language.elided[word] != nil { return !isVowel }
		return !language.elided.values.contains(word) || isVowel
	}
}
