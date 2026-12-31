// packages/features/dictionary/src/ios/engine/Vocabulary.swift

/// One language: its dictionary (build-dictionaries.cjs) and its words in
/// context (build-word-context.cjs), read where VocabularyImage laid them.
/// Nothing here is an object per word, and nothing is copied when it opens.
public final class Vocabulary: Sendable {
	/// The words that follow a context, with their score there, best first.
	struct Followers {
		let words: [Int]
		let scores: [Int]

		/// The score of a word here, or nil.
		func score(of word: Int) -> Int? {
			words.firstIndex(of: word).map { scores[$0] }
		}
	}

	/// Texts one after the other.
	private struct Packed: @unchecked Sendable {
		let bytes: UnsafeBufferPointer<UInt8>
		let starts: UnsafeBufferPointer<Int32>

		var count: Int { starts.count - 1 }

		subscript(_ i: Int) -> UnsafeBufferPointer<UInt8> {
			UnsafeBufferPointer(rebasing: bytes[Int(starts[i])..<Int(starts[i + 1])])
		}
	}

	/// The lines « key TAB rest » of a section, sorted by key.
	private struct Lines: @unchecked Sendable {
		let bytes: UnsafeBufferPointer<UInt8>
		let starts: UnsafeBufferPointer<Int32>

		/// The rest of a key's line, or nil.
		func find(_ key: [UInt8]) -> UnsafeBufferPointer<UInt8>? {
			var low = 0
			var high = starts.count - 1
			while low <= high {
				let middle = (low + high) / 2
				let at = Int(starts[middle])
				let order = compare(at, key)
				if order == 0 {
					let from = at + key.count + 1
					var to = from
					while to < bytes.count, bytes[to] != Vocabulary.lineFeed { to += 1 }
					return UnsafeBufferPointer(rebasing: bytes[from..<to])
				}
				if order < 0 { low = middle + 1 } else { high = middle - 1 }
			}
			return nil
		}

		private func compare(_ at: Int, _ key: [UInt8]) -> Int {
			for i in key.indices {
				let mine = bytes[at + i] == Vocabulary.tab ? -1 : Int(bytes[at + i])
				if mine != Int(key[i]) { return mine - Int(key[i]) }
			}
			return bytes[at + key.count] == Vocabulary.tab ? 0 : 1
		}
	}

	/// Where the words that speak for another one stand: three, two and one before it, then one after it.
	static let positions = 4
	/// The classes of what is no word of this language: any other word, the marks of Context, and nothing at all.
	private static let unknownClass = 0
	private static let startClass = 1
	private static let breakClass = 2
	private static let noClass = 3
	private static let lineFeed: UInt8 = 0x0A
	private static let tab: UInt8 = 0x09
	private static let space: UInt8 = 0x20
	private static let colon: UInt8 = 0x3A
	private static let semicolon: UInt8 = 0x3B
	/// How many letters of a word its line in the lexicon is found by.
	private static let lexiconKey = 2

	public let language: String
	/// The letters its words use.
	let alphabet: Units
	/// How many words, the most frequent first, the context data chose to predict.
	let predictedCount: Int
	/// Keeps the bytes below alive.
	private let file: WordFile
	private let words: Packed
	private let folds: Packed
	private nonisolated(unsafe) let alone: UnsafeBufferPointer<UInt8>
	private nonisolated(unsafe) let slots: UnsafeBufferPointer<Int32>
	private nonisolated(unsafe) let byFold: UnsafeBufferPointer<Int32>
	/// The words shown otherwise than in lower case.
	private let shown: Packed
	private nonisolated(unsafe) let shownPlaces: UnsafeBufferPointer<Int32>
	private let lexicon: Lines
	private let accents: Lines
	private let pairs: Lines
	private let triples: Lines
	/// The class of each word, by place, and how much each class around a word speaks for each other one
	/// (word-grammar.cjs).
	private nonisolated(unsafe) let classes: UnsafeBufferPointer<UInt8>
	private nonisolated(unsafe) let grammar: UnsafeBufferPointer<UInt8>
	private let classCount: Int
	/// The classes of the nouns (word-nouns.cjs), a letter each, and a bit for each of them by place.
	private let nounClasses: Units
	private nonisolated(unsafe) let nouns: UnsafeBufferPointer<UInt8>

	/// - Parameter file: What VocabularyImage built.
	public init(_ file: WordFile) throws {
		let bytes = file.bytes
		let align = VocabularyImage.align
		let headSize = (1 + 2 * VocabularyImage.Section.allCases.count) * align
		func number(_ index: Int) -> Int { Int(bytes.load(fromByteOffset: index * align, as: Int32.self)) }
		guard bytes.count > headSize, number(0) == Int(VocabularyImage.format) else {
			throw WordDataError("a vocabulary image of another format")
		}
		func part(_ section: VocabularyImage.Section) throws -> UnsafeRawBufferPointer {
			let from = number(1 + 2 * section.rawValue)
			let size = number(2 + 2 * section.rawValue)
			guard from >= headSize, size >= 0, from + size <= bytes.count else {
				throw WordDataError("a vocabulary image cut short at \(section)")
			}
			return UnsafeRawBufferPointer(rebasing: bytes[from..<(from + size)])
		}
		func text(_ section: VocabularyImage.Section) throws -> UnsafeBufferPointer<UInt8> {
			try part(section).bindMemory(to: UInt8.self)
		}
		func numbers(_ section: VocabularyImage.Section) throws -> UnsafeBufferPointer<Int32> {
			try part(section).bindMemory(to: Int32.self)
		}
		self.file = file
		language = String(decoding: try part(.language), as: UTF8.self)
		alphabet = Units(String(decoding: try part(.alphabet), as: UTF8.self).utf16)
		predictedCount = Int(try numbers(.predicted)[0])
		words = Packed(bytes: try text(.words), starts: try numbers(.wordStarts))
		folds = Packed(bytes: try text(.folds), starts: try numbers(.foldStarts))
		alone = try text(.alone)
		slots = try numbers(.slots)
		byFold = try numbers(.byFold)
		shown = Packed(bytes: try text(.shown), starts: try numbers(.shownStarts))
		shownPlaces = try numbers(.shownPlaces)
		lexicon = Lines(bytes: try text(.lexicon), starts: try numbers(.lexiconStarts))
		accents = Lines(bytes: try text(.accents), starts: try numbers(.accentStarts))
		pairs = Lines(bytes: try text(.pairs), starts: try numbers(.pairStarts))
		triples = Lines(bytes: try text(.triples), starts: try numbers(.tripleStarts))
		classes = try text(.classes)
		grammar = try text(.grammar)
		nounClasses = Units(String(decoding: try part(.nounClasses), as: UTF8.self).utf16)
		nouns = try text(.nouns)
		classCount = Int((Double(grammar.count) / Double(Vocabulary.positions)).squareRoot().rounded())
		guard classCount * classCount * Vocabulary.positions == grammar.count else {
			throw WordDataError("a grammar of \(grammar.count) scores")
		}
	}

	private static func units(_ bytes: UnsafeBufferPointer<UInt8>) -> Units {
		var out = Units()
		out.reserveCapacity(bytes.count)
		var i = 0
		while i < bytes.count {
			let (unit, size) = decode(bytes, i)
			out.append(unit)
			i += size
		}
		return out
	}

	/// One letter and how many bytes it takes: no letter of charset.txt takes more than three.
	private static func decode(_ bytes: UnsafeBufferPointer<UInt8>, _ i: Int) -> (UInt16, Int) {
		let first = UInt16(bytes[i])
		if first < 0x80 { return (first, 1) }
		let second = UInt16(bytes[i + 1] & 0x3F)
		if first < 0xE0 { return ((first & 0x1F) << 6 | second, 2) }
		return ((first & 0x0F) << 12 | second << 6 | UInt16(bytes[i + 2] & 0x3F), 3)
	}

	private static func bytes(_ word: Units) -> [UInt8] {
		var out = [UInt8]()
		out.reserveCapacity(2 * word.count)
		for c in word {
			if c < 0x80 {
				out.append(UInt8(c))
			} else if c < 0x800 {
				out.append(UInt8(0xC0 | c >> 6))
				out.append(UInt8(0x80 | c & 0x3F))
			} else {
				out.append(UInt8(0xE0 | c >> 12))
				out.append(UInt8(0x80 | c >> 6 & 0x3F))
				out.append(UInt8(0x80 | c & 0x3F))
			}
		}
		return out
	}

	private static func same(_ a: UnsafeBufferPointer<UInt8>, _ b: [UInt8]) -> Bool {
		a.count == b.count && a.elementsEqual(b)
	}

	private static func followers(_ rest: UnsafeBufferPointer<UInt8>) -> Followers {
		var words: [Int] = []
		var scores: [Int] = []
		var score = 0
		var decimal = 0
		var place = 0
		// A number is a score until its colon is missing: both readings go along.
		for i in 0...rest.count {
			let c = i < rest.count ? rest[i] : space
			switch c {
			case colon:
				score = decimal
			case space, semicolon:
				words.append(place)
				scores.append(score)
			default:
				let digit = Int(c) - (c <= 0x39 ? 0x30 : 0x61 - 10)
				decimal = decimal * 10 + digit
				place = place * 36 + digit
				continue
			}
			decimal = 0
			place = 0
		}
		return Followers(words: words, scores: scores)
	}

	// ======= Questions =======

	/// The words after one word, or nil.
	func after(_ before: Units) -> Followers? {
		pairs.find(Vocabulary.bytes(before)).map(Vocabulary.followers)
	}

	/// The words after two words, or nil.
	func after(_ first: Units, _ second: Units) -> Followers? {
		first.isEmpty ? nil : triples.find(Vocabulary.bytes(first + [UInt16(Vocabulary.space)] + second)).map(Vocabulary.followers)
	}

	/// The place of a lower-case word that may be offered or corrected to, or nil.
	func place(of word: Units) -> Int? {
		let bytes = Vocabulary.bytes(word)
		var slot = bytes.withUnsafeBufferPointer(VocabularyImage.hash) & (slots.count - 1)
		while slots[slot] != 0 {
			let place = Int(slots[slot]) - 1
			if Vocabulary.same(words[place], bytes) { return place }
			slot = (slot + 1) & (slots.count - 1)
		}
		return nil
	}

	/// Whether the nouns have a class, named by its letter.
	func hasNounClass(_ nounClass: Units) -> Bool { nounClass.count == 1 && nounClasses.contains(nounClass[0]) }

	/// Whether a word is a noun of some class.
	func isNoun(_ place: Int) -> Bool { nouns[place] != 0 }

	/// Whether a word is a noun of a class the nouns have (hasNounClass).
	func isNoun(_ place: Int, _ nounClass: Units) -> Bool {
		nouns[place] >> nounClasses.firstIndex(of: nounClass[0])! & 1 != 0
	}

	/// The class of a word around another one, or of a mark of Context; empty when there is none.
	func classOf(_ around: Units) -> Int {
		if around.isEmpty { return Vocabulary.noClass }
		if around == Context.start { return Vocabulary.startClass }
		if around == Context.break { return Vocabulary.breakClass }
		return place(of: around).map { Int(classes[$0]) } ?? Vocabulary.unknownClass
	}

	/// How much a class at one position speaks for a word there, in the unit of the scores.
	func agreement(_ position: Int, _ around: Int, _ place: Int) -> Int {
		Int(Int8(bitPattern: grammar[(position * classCount + around) * classCount + Int(classes[place])]))
	}

	func word(_ place: Int) -> Units { Vocabulary.units(words[place]) }

	/// The letter of a word at a position, or nil past its end.
	func letter(of place: Int, at position: Int) -> UInt16? {
		let bytes = words[place]
		var i = 0
		var left = position
		while i < bytes.count {
			let (unit, size) = Vocabulary.decode(bytes, i)
			if left == 0 { return unit }
			left -= 1
			i += size
		}
		return nil
	}

	/// Whether a word comes before another in the order of letters. UTF-8 sorts as the letters do.
	func isBefore(_ a: Int, _ b: Int) -> Bool { words[a].lexicographicallyPrecedes(words[b]) }

	private func shownIndex(_ place: Int) -> Int? {
		var low = 0
		var high = shownPlaces.count - 1
		while low <= high {
			let middle = (low + high) / 2
			let found = Int(shownPlaces[middle])
			if found == place { return middle }
			if found < place { low = middle + 1 } else { high = middle - 1 }
		}
		return nil
	}

	/// The word with its own capitals.
	func shown(_ place: Int) -> Units {
		shownIndex(place).map { Vocabulary.units(shown[$0]) } ?? word(place)
	}

	/// Its score without context.
	func alone(_ place: Int) -> Int { Int(alone[place]) }

	/// Whether a word is only a name: the context data write it with a capital, and no dictionary lists it.
	func isOnlyName(_ word: Units) -> Bool {
		guard let place = place(of: word), shownIndex(place) != nil else { return false }
		return !isListed(word)
	}

	/// Goes through every known word once: those with a score, then those the dictionary only lists. They are read
	/// where they are, without a list of them all.
	/// - Parameter visit: Receives a word in lower case and its score without context, 0 for one no text shows.
	public func each(_ visit: (String, Int) -> Void) {
		for place in 0..<words.count { visit(String(decoding: words[place], as: UTF8.self), alone(place)) }
		for start in lexicon.starts {
			let line = lexicon.bytes[Int(start)...].prefix { $0 != Vocabulary.lineFeed }.drop { $0 != Vocabulary.tab }
			for listed in line.dropFirst().split(separator: Vocabulary.space) {
				let text = String(decoding: listed, as: UTF8.self)
				if place(of: Units(text.utf16)) == nil { visit(text, 0) }
			}
		}
	}

	/// Whether a lower-case word exists.
	public func knows(_ word: Units) -> Bool { place(of: word) != nil || isListed(word) }

	/// Whether the dictionary lists a word, as often as it is used or not.
	func isListed(_ word: Units) -> Bool {
		guard !word.isEmpty, let line = lexicon.find(Vocabulary.bytes(Units(word.prefix(Vocabulary.lexiconKey)))) else {
			return false
		}
		let sought = Vocabulary.bytes(word)
		var at = 0
		while at < line.count {
			var end = at
			while end < line.count, line[end] != Vocabulary.space { end += 1 }
			if end - at == sought.count, Vocabulary.same(UnsafeBufferPointer(rebasing: line[at..<end]), sought) { return true }
			at = end + 1
		}
		return false
	}

	/// The one accented word an unaccented spelling stands for, or nil.
	func accented(_ fold: [UInt8]) -> Units? { accents.find(fold).map(Vocabulary.units) }

	/// The positions, in the order of the folded words, of those that start with a prefix.
	func folds(startingWith prefix: [UInt8]) -> Range<Int> {
		// Every folded word that starts with the prefix follows the first one that is not before it.
		let from = partition { fold in fold.lexicographicallyPrecedes(prefix) }
		let to = partition(from: from) { fold in fold.starts(with: prefix) }
		return from..<to
	}

	/// The positions of the words folded as this one.
	func folds(equalTo fold: [UInt8]) -> Range<Int> {
		let from = partition { $0.lexicographicallyPrecedes(fold) }
		var to = from
		while to < folds.count, Vocabulary.same(folds[to], fold) { to += 1 }
		return from..<to
	}

	/// The position after the last one that starts with a prefix, from the first one that does.
	func endOfFolds(from first: Int, _ prefix: ArraySlice<UInt8>) -> Int {
		var from = first
		var to = folds.count
		// Most starts are those of a few words: the end is looked for nearby first.
		var step = 1
		while from + step < to {
			if folds[from + step].starts(with: prefix) { from += step } else { to = from + step }
			step *= 2
		}
		return partition(from: from, to: to) { $0.starts(with: prefix) }
	}

	/// The first position that fails a test the ones before it pass.
	private func partition(from: Int = 0, to: Int? = nil, _ passes: (UnsafeBufferPointer<UInt8>) -> Bool) -> Int {
		var low = from
		var high = to ?? folds.count
		while low < high {
			let middle = (low + high) / 2
			if passes(folds[middle]) { low = middle + 1 } else { high = middle }
		}
		return low
	}

	/// The score without context of the word at a position.
	func aloneAtFold(_ position: Int) -> Int { Int(alone[Int(byFold[position])]) }

	func placeAtFold(_ position: Int) -> Int { Int(byFold[position]) }

	/// How many folded words there are.
	var foldCount: Int { folds.count }

	/// The folded word at a position.
	func fold(at position: Int) -> UnsafeBufferPointer<UInt8> { folds[position] }
}
