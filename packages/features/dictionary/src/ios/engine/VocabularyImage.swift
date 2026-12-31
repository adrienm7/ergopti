// packages/features/dictionary/src/ios/engine/VocabularyImage.swift

/// The words of one language as they lie in memory, written once when the app
/// is built. The keyboard maps the result (WordFile) instead of reading,
/// numbering and sorting tens of thousands of words each time it opens.
///
/// A header names the format, then gives the place and the length of each
/// section in bytes; numbers are little-endian and stand on four-byte limits.
public enum VocabularyImage {
	enum Section: Int, CaseIterable {
		case language, alphabet, predicted
		case words, wordStarts, folds, foldStarts, alone, slots, byFold
		case shown, shownStarts, shownPlaces
		case lexicon, lexiconStarts, accents, accentStarts
		case pairs, pairStarts, triples, tripleStarts
		case classes, grammar, nounClasses, nouns
	}

	/// « EWV3 »: changes with the sections, so that an image of another version is refused.
	static let format: Int32 = 0x3356_5745
	private static let dictionaryFormat = "1"
	private static let contextFormat = "3"
	private static let indexBase = 36
	static let align = MemoryLayout<Int32>.size
	/// Slots of the word table for each word: a power of two follows.
	private static let slotsPerWord = 2
	private static let lineFeed: UInt8 = 0x0A
	private static let tab: UInt8 = 0x09
	private static let space: UInt8 = 0x20
	private static let colon: UInt8 = 0x3A

	/// Texts one after the other.
	private struct Packed {
		var bytes: [UInt8] = []
		var starts: [Int32] = [0]

		mutating func add(_ text: [UInt8]) {
			bytes.append(contentsOf: text)
			starts.append(Int32(bytes.count))
		}
	}

	/// The words that may be offered, numbered from the most frequent.
	private struct Numbered {
		var places: [[UInt8]: Int32] = [:]
		var words: [Units] = []
		var alone: [UInt8] = []
		var shown = Packed()
		var shownPlaces: [Int32] = []

		/// Numbers the words of the lines « score, separator, words ».
		mutating func add(_ lines: ArraySlice<UInt8>, separator: UInt8, letters: Letters) throws {
			for line in lines.split(separator: lineFeed) {
				guard let cut = line.firstIndex(of: separator), let score = UInt8(text(line[..<cut])) else {
					throw WordDataError("words without a score: « \(text(line.prefix(40))) »")
				}
				for display in line[(cut + 1)...].split(separator: space) {
					guard let word = letters.toLower(Units(text(display).utf16)) else {
						throw WordDataError("a word with other signs than letters: « \(text(display)) »")
					}
					let packed = utf8(word)
					guard places[packed] == nil else { continue }
					places[packed] = Int32(words.count)
					if packed != Array(display) {
						shownPlaces.append(Int32(words.count))
						shown.add(Array(display))
					}
					words.append(word)
					alone.append(score)
				}
			}
		}
	}

	/// - Parameters:
	///   - dictionary: The bytes of <language>.txt.
	///   - context: The bytes of context.txt.
	public static func build(dictionary: [UInt8], context: [UInt8], letters: Letters) throws -> [UInt8] {
		let language = try header(dictionary, "language ")
		let named = try header(context, "language ")
		guard language == named else { throw WordDataError("the context of \(named) beside the words of \(language)") }
		for (file, format) in [(dictionary, dictionaryFormat), (context, contextFormat)]
		where try header(file, "format ") != format {
			throw WordDataError("word data of another format")
		}
		var numbered = Numbered()
		try numbered.add(try section(context, "words", "pairs"), separator: colon, letters: letters)
		let predicted = numbered.words.count
		try numbered.add(try section(dictionary, "frequent", "lexicon"), separator: tab, letters: letters)

		let classes = try hexadecimal(section(context, "classes", "grammar"))
		guard classes.count == numbered.words.count else {
			throw WordDataError("\(classes.count) classes for \(numbered.words.count) words of \(language)")
		}

		var parts: [Section: [UInt8]] = [
			.classes: classes,
			.grammar: try hexadecimal(section(context, "grammar", "nouns")),
			.language: Array(language.utf8),
			.predicted: raw([Int32(predicted)]),
			.alone: numbered.alone,
			.shown: numbered.shown.bytes,
			.shownStarts: raw(numbered.shown.starts),
			.shownPlaces: raw(numbered.shownPlaces)
		]
		let (nounClasses, nouns) = try nouns(section(context, "nouns", "end"), count: numbered.words.count)
		parts[.nounClasses] = nounClasses
		parts[.nouns] = nouns
		addWords(numbered, letters, to: &parts)
		for (from, name, next, content, starts) in [
			(dictionary, "lexicon", "accents", Section.lexicon, Section.lexiconStarts),
			(dictionary, "accents", "completions", .accents, .accentStarts),
			(context, "pairs", "triples", .pairs, .pairStarts),
			(context, "triples", "classes", .triples, .tripleStarts)
		] {
			let lines = Array(try section(from, name, next))
			parts[content] = lines
			// English lists no accents: a section without a line has no first one to read.
			parts[starts] = raw(lines.indices.filter { $0 == 0 || lines[$0 - 1] == lineFeed }.map(Int32.init))
		}
		return assemble(parts)
	}

	/// The lines « class TAB places in base 36 » of the nouns (word-nouns.cjs): their letters, and a bit for each of them
	/// by place.
	private static func nouns(_ lines: ArraySlice<UInt8>, count: Int) throws -> ([UInt8], [UInt8]) {
		var names: [UInt8] = []
		var found = [UInt8](repeating: 0, count: count)
		for line in lines.split(separator: lineFeed) {
			guard line.count > 1, line[line.startIndex + 1] == tab, names.count < UInt8.bitWidth else {
				throw WordDataError("a class of nouns is one letter, \(UInt8.bitWidth) at most")
			}
			let bit = UInt8(1) << names.count
			names.append(line[line.startIndex])
			for word in line[(line.startIndex + 2)...].split(separator: space) {
				guard let place = Int(text(word), radix: indexBase), place < count else {
					throw WordDataError("a noun at « \(text(word)) » of \(count) words")
				}
				found[place] |= bit
			}
		}
		return (names, found)
	}

	private static func addWords(_ numbered: Numbered, _ letters: Letters, to parts: inout [Section: [UInt8]]) {
		var words = Packed()
		for word in numbered.words { words.add(utf8(word)) }
		let plain = numbered.words.map(letters.fold)
		let order = plain.indices.sorted {
			plain[$0] == plain[$1] ? $0 < $1 : plain[$0].lexicographicallyPrecedes(plain[$1])
		}
		var folds = Packed()
		for place in order { folds.add(plain[place]) }

		var size = 1
		while size < numbered.words.count * slotsPerWord { size *= 2 }
		var slots = [Int32](repeating: 0, count: size)
		for (word, place) in numbered.places.sorted(by: { $0.value < $1.value }) {
			var slot = word.withUnsafeBufferPointer(hash) & (size - 1)
			while slots[slot] != 0 { slot = (slot + 1) & (size - 1) }
			slots[slot] = place + 1
		}
		let used = Set(numbered.words.joined())
		parts[.alphabet] = utf8(letters.all.filter(used.contains))
		parts[.words] = words.bytes
		parts[.wordStarts] = raw(words.starts)
		parts[.folds] = folds.bytes
		parts[.foldStarts] = raw(folds.starts)
		parts[.byFold] = raw(order.map(Int32.init))
		parts[.slots] = raw(slots)
	}

	private static func assemble(_ parts: [Section: [UInt8]]) -> [UInt8] {
		var head: [Int32] = [format]
		var body: [UInt8] = []
		let headSize = (1 + 2 * Section.allCases.count) * align
		for section in Section.allCases {
			let part = parts[section]!
			head += [Int32(headSize + body.count), Int32(part.count)]
			body += part
			body += [UInt8](repeating: 0, count: (align - body.count % align) % align)
		}
		return raw(head) + body
	}

	// ======= Bytes =======

	/// FNV-1a: spreads short words well.
	static func hash(_ word: UnsafeBufferPointer<UInt8>) -> Int {
		var hash: UInt32 = 2_166_136_261
		for byte in word { hash = (hash ^ UInt32(byte)) &* 16_777_619 }
		return Int(hash ^ (hash >> 15))
	}

	static func utf8(_ units: Units) -> [UInt8] {
		Array(String(decoding: units, as: UTF16.self).utf8)
	}

	private static func text(_ bytes: ArraySlice<UInt8>) -> String {
		String(decoding: bytes, as: UTF8.self)
	}

	/// The bytes written as two hexadecimal digits each, in as many lines as wanted.
	private static func hexadecimal(_ lines: ArraySlice<UInt8>) throws -> [UInt8] {
		let digits = try lines.filter { $0 != lineFeed }.map { sign in
			guard let digit = Character(Unicode.Scalar(sign)).hexDigitValue else {
				throw WordDataError("no hexadecimal digit: \(sign)")
			}
			return UInt8(digit)
		}
		return stride(from: 0, to: digits.count - 1, by: 2).map { digits[$0] << 4 | digits[$0 + 1] }
	}

	private static func raw(_ numbers: [Int32]) -> [UInt8] {
		numbers.flatMap { number in withUnsafeBytes(of: number.littleEndian, Array.init) }
	}

	private static func find(_ sought: String, in file: [UInt8], from: Int = 0) -> Int? {
		let sought = Array(sought.utf8)
		var i = from
		while i + sought.count <= file.count {
			if file[i] == sought[0], file[i..<(i + sought.count)].elementsEqual(sought) { return i }
			i += 1
		}
		return nil
	}

	private static func header(_ file: [UInt8], _ name: String) throws -> String {
		guard let at = find("\n@\(name)", in: file) else { throw WordDataError("word data without @\(name)") }
		return text(file[(at + 2 + name.utf8.count)...].prefix { $0 != lineFeed })
	}

	/// The lines of a section, each with its line feed.
	private static func section(_ file: [UInt8], _ name: String, _ next: String) throws -> ArraySlice<UInt8> {
		guard let at = find("\n@\(name)\n", in: file),
			let end = find("\n@\(next)\n", in: file, from: at + name.utf8.count + 2)
		else { throw WordDataError("word data cut short: no @\(next) after @\(name)") }
		return file[(at + name.utf8.count + 3)..<(end + 1)]
	}
}
