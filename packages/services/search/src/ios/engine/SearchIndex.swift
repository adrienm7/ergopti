// packages/services/search/src/ios/engine/SearchIndex.swift

/// One thing a search may find, as the caller gives it.
public struct SearchEntry: Sendable {
	let id, language, title, description, section: String
	let synonyms, keywords: [String]

	/// - Parameters:
	///   - language: The one its texts are written in, « fr ».
	///   - synonyms: Other names and everyday complaints, each a short text.
	///   - keywords: What it holds, such as the names of its choices.
	public init(
		id: String, language: String, title: String, description: String = "", section: String = "", synonyms: [String] = [],
		keywords: [String] = []
	) {
		(self.id, self.language, self.title, self.description, self.section) = (id, language, title, description, section)
		(self.synonyms, self.keywords) = (synonyms, keywords)
	}
}

/// One answer of a search.
public struct SearchResult: Sendable {
	/// How a typed word was answered.
	public enum Kind: String, Sendable { case word, start, stem, slip, synonym }

	/// The text of an entry that answered.
	public enum Field: String, Sendable, CaseIterable { case title, synonyms, keywords, description, section }

	public struct Reason: Sendable {
		public let word: String
		public let kind: Kind
		public let field: Field
	}

	public let id: String
	/// That of the entry that answers: the parts to highlight are places in its texts.
	public let language: String
	/// From 0 to 1.
	public let score: Double
	/// False for a « maybe », to be shown as such.
	public let isSure: Bool
	public let reasons: [Reason]
	/// The parts to highlight, in UTF-16 units.
	public let inTitle, inDescription: [Range<Int>]
}

/// Finds what someone means in a list of entries, as index.js and search.js do: the same cases hold the three ports.
/// Read once, then asked for each letter typed. To be made when a search opens, not before.
public struct SearchIndex: Sendable {
	/// The scores are given with this many steps, so that the ports agree.
	private static let steps = 10000.0

	/// A written word, once for each language.
	struct Word: Sendable {
		let text, stem, sound: Units
		let isEmpty: Bool
		fileprivate var entries = 0
		fileprivate var lastEntry = -1
		fileprivate var weight = 0.0

		fileprivate init(_ text: Units, _ language: Language) {
			self.text = text
			stem = SearchText.stem(text, language)
			sound = SearchText.sound(text, language)
			isEmpty = language.empty.contains(text)
		}
	}

	/// A typed word, with what each written word answers it, by its place in the vocabulary.
	struct Typed {
		let text, stem, sound: Units
		let isLast, isEmpty: Bool
		fileprivate var weight = 0.0
		fileprivate var answers: [SearchWords.Answer?] = []

		fileprivate init(_ text: Units, isLast: Bool, _ language: Language) {
			(self.text, self.isLast) = (text, isLast)
			stem = SearchText.stem(text, language)
			sound = SearchText.sound(text, language)
			isEmpty = language.empty.contains(text)
		}

		fileprivate mutating func keep(_ at: Int, _ found: SearchWords.Answer) {
			if let known = answers[at], known.value >= found.value { return }
			answers[at] = found
		}
	}

	private struct Phrase: Sendable {
		let field: SearchResult.Field
		/// The places of its words in the vocabulary, then in the text.
		let words: [Int]
		let places: [Range<Int>]
		var weight = 0.0
	}

	private struct Entry: Sendable {
		let id: String
		let order: Int
		var phrases: [Phrase] = []
	}

	private struct Group: Sendable {
		let code: String
		let language: Language
		var byText: [Units: Int] = [:]
		var words: [Word] = []
		var entries: [Entry] = []

		mutating func word(_ text: Units) -> Int {
			if let known = byText[text] { return known }
			byText[text] = words.count
			words.append(Word(text, language))
			return words.count - 1
		}

		mutating func add(_ given: SearchEntry, _ order: Int) {
			var entry = Entry(id: given.id, order: order)
			for field in SearchResult.Field.allCases {
				for text in SearchIndex.texts(given, field) {
					let tokens = SearchText.split(text)
					if tokens.isEmpty { continue }
					let said = tokens.map { word($0.text) }
					for at in said where words[at].lastEntry != order {
						words[at].entries += 1
						words[at].lastEntry = order
					}
					entry.phrases.append(Phrase(field: field, words: said, places: tokens.map { $0.start..<$0.end }))
				}
			}
			entries.append(entry)
		}

		/// Weighs the words, then the phrases, once every entry is known.
		mutating func weigh() {
			for at in words.indices {
				let common = 1 / (1 + Double(words[at].entries - 1) / Double(SearchData.commonFrom)).squareRoot()
				words[at].weight = words[at].isEmpty ? SearchData.emptyWeight : common
			}
			for entry in entries.indices {
				for phrase in entries[entry].phrases.indices {
					entries[entry].phrases[phrase].weight = entries[entry].phrases[phrase].words.reduce(0) { $0 + words[$1].weight }
				}
			}
		}
	}

	/// What answered one typed word best in an entry.
	private struct Best {
		let value: Double
		let kind: SearchResult.Kind
		let field: SearchResult.Field
	}

	private struct Hit {
		let group: Int
		let entry: Entry
		let score: Double
		let best: [Best?]
	}

	private var groups: [Group] = []
	private let near: [UInt16: Units]

	/// - Parameter near: The letters around each letter of the layout in use: a slip onto one of them counts less.
	/// - Precondition: Each language is one the search has words for.
	public init(_ entries: [SearchEntry], near: [Character: String] = [:]) {
		self.near = Dictionary(
			near.compactMap { letter, around in letter.utf16.first.map { ($0, Units(around.utf16)) } }, uniquingKeysWith: { first, _ in first })
		for (order, entry) in entries.enumerated() {
			let at = groups.firstIndex { $0.code == entry.language } ?? groups.count
			if at == groups.count {
				guard let language = SearchData.language(entry.language) else {
					preconditionFailure("search: no data for the language \(entry.language)")
				}
				groups.append(Group(code: entry.language, language: language))
			}
			groups[at].add(entry, order)
		}
		for at in groups.indices { groups[at].weigh() }
	}

	private static func texts(_ entry: SearchEntry, _ field: SearchResult.Field) -> [String] {
		switch field {
		case .title: return [entry.title]
		case .synonyms: return entry.synonyms
		case .keywords: return entry.keywords
		case .description: return [entry.description]
		case .section: return [entry.section]
		}
	}

	/// The entries that answer, the best first; the order of the entries settles a tie.
	public func search(_ query: String, limit: Int = SearchIndex.usualLimit) -> [SearchResult] {
		let typed = groups.map { prepare(query, $0) }
		var hits: [Hit] = []
		for at in groups.indices { hits += answering(typed[at], at) }
		hits.sort { $0.score == $1.score ? $0.entry.order < $1.entry.order : $0.score > $1.score }
		var seen: Set<String> = []
		return hits.filter { seen.insert($0.entry.id).inserted }.prefix(limit).map { shown($0, typed[$0.group]) }
	}

	public static let usualLimit = SearchData.limit

	/// Fills what the vocabulary answers to one typed word; slips only when nothing answers it as it is.
	private func answer(_ typed: inout Typed, _ group: Group) {
		typed.answers = group.words.map { SearchWords.match(typed, $0) }
		if typed.answers.contains(where: { $0 != nil && $0?.kind != .slip }) { return }
		for at in group.words.indices {
			if let found = SearchWords.matchSlip(typed, group.words[at], near) { typed.keep(at, found) }
		}
		// Two written words typed as one: each answers it.
		let least = SearchData.partFrom
		if typed.text.count < 2 * least { return }
		for at in least...(typed.text.count - least) {
			guard let left = group.byText[Units(typed.text[..<at])], let right = group.byText[Units(typed.text[at...])] else { continue }
			for word in [left, right] { typed.keep(word, SearchWords.Answer(value: SearchData.joined, kind: .word)) }
		}
	}

	private func weight(_ typed: Typed, _ group: Group) -> Double {
		if typed.isEmpty { return SearchData.emptyWeight }
		if let known = group.byText[typed.text] { return group.words[known].weight }
		var (best, weight) = (0.0, SearchData.unknownWeight)
		for (at, found) in typed.answers.enumerated() {
			guard let found, found.value > best else { continue }
			(best, weight) = (found.value, group.words[at].weight)
		}
		return weight
	}

	private func prepare(_ query: String, _ group: Group) -> [Typed] {
		let tokens = SearchText.split(query)
		let length = query.utf16.count
		var typed = tokens.enumerated().map { at, token in
			Typed(token.text, isLast: at == tokens.count - 1 && token.end == length, group.language)
		}
		for at in typed.indices { answer(&typed[at], group) }
		// Two typed words that are one written word answer it together.
		for at in typed.indices.dropLast() {
			guard let word = group.byText[typed[at].text + typed[at + 1].text] else { continue }
			let found = SearchWords.Answer(value: SearchData.joined, kind: .word)
			typed[at].keep(word, found)
			typed[at + 1].keep(word, found)
		}
		for at in typed.indices { typed[at].weight = weight(typed[at], group) }
		return typed
	}

	/// What one text answers: its part of the query, and the part of the text that is asked.
	private func worth(_ phrase: Phrase, _ typed: [Typed], _ whole: Double, _ group: Group, _ best: inout [Best?]) -> Double {
		let field = SearchData.fields[SearchResult.Field.allCases.firstIndex(of: phrase.field)!]
		var answered = 0.0
		var said = [Double](repeating: 0, count: phrase.words.count)
		for (place, one) in typed.enumerated() {
			var top = 0.0
			for (at, word) in phrase.words.enumerated() {
				guard let found = one.answers[word] else { continue }
				said[at] = max(said[at], found.value)
				top = max(top, found.value)
				let value = found.value * field
				if value > best[place]?.value ?? 0 { best[place] = Best(value: value, kind: found.kind, field: phrase.field) }
			}
			answered += top * one.weight
		}
		let covered = zip(said, phrase.words).reduce(0) { $0 + $1.0 * group.words[$1.1].weight }
		let share = SearchData.coverLeast + (1 - SearchData.coverLeast) * (covered / phrase.weight)
		return field * (answered / whole) * share
	}

	/// The entries of one language that answer.
	private func answering(_ typed: [Typed], _ at: Int) -> [Hit] {
		if typed.isEmpty { return [] }
		let whole = typed.reduce(0) { $0 + $1.weight }
		return groups[at].entries.compactMap { entry in
			var best = [Best?](repeating: nil, count: typed.count)
			let phrase = entry.phrases.reduce(0) { max($0, worth($1, typed, whole, groups[at], &best)) }
			let together = zip(best, typed).reduce(0) { sum, pair in sum + (pair.0.map { $0.value * pair.1.weight } ?? 0) }
			let value = SearchData.phraseShare * phrase + (1 - SearchData.phraseShare) * (together / whole)
			let score = (value * SearchIndex.steps + 0.5).rounded(.down) / SearchIndex.steps
			return score < SearchData.shownFrom ? nil : Hit(group: at, entry: entry, score: score, best: best)
		}
	}

	/// What the caller gets of an answer: sure when it is worth enough and answers most of the words that say something.
	private func shown(_ hit: Hit, _ typed: [Typed]) -> SearchResult {
		func places(_ field: SearchResult.Field) -> [Range<Int>] {
			hit.entry.phrases.filter { $0.field == field }.flatMap { phrase in
				zip(phrase.words, phrase.places).filter { word, _ in typed.contains { !$0.isEmpty && $0.answers[word] != nil } }.map(\.1)
			}
		}
		let reasons = zip(typed, hit.best).compactMap { one, found in
			found.flatMap { found in
				one.isEmpty
					? nil
					: SearchResult.Reason(
						word: String(decoding: one.text, as: UTF16.self), kind: found.field == .synonyms ? .synonym : found.kind, field: found.field)
			}
		}
		let asks = typed.filter { !$0.isEmpty }.count
		let isSure = hit.score >= SearchData.sureFrom && Double(reasons.count) >= SearchData.sureShare * Double(asks)
		return SearchResult(
			id: hit.entry.id, language: groups[hit.group].code, score: hit.score, isSure: isSure, reasons: reasons,
			inTitle: places(.title), inDescription: places(.description))
	}
}
