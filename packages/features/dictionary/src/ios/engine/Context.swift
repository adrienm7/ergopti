// packages/features/dictionary/src/ios/engine/Context.swift

/// What stands before the cursor: the word being typed and the two before it.
/// Reads a text the way build-word-context.cjs read the sentences.
public struct Context: Sendable {
	/// The start of a sentence.
	public static let start = Units("^".utf16)
	/// A number, a quote or a bracket: nothing to rank from.
	public static let `break` = Units("#".utf16)
	private static let sentenceEnds = Set(".!?…:;\n".utf16)
	private static let breaks = Set(",()«»\"“”–—".utf16)
	private static let dot = Units(".".utf16)[0]
	private static let ellipsis = Units("…".utf16)[0]
	private static let straightApostrophe = Units("'".utf16)[0]
	/// What a word takes a capital after, as Shift does, and the signs that the capital goes through.
	private static let capitalAfter = Set("!?\n".utf16)
	private static let crossed = Set("\"'’‘“”„‚‹›«»()[]{}¿¡".utf16)
	private static let colon = Units(":".utf16)
	private static let frenchQuote = Units("«".utf16)

	/// The word before the first one, in lower case; empty when unknown.
	public let third: Units
	/// The word before the previous one, in lower case; empty when unknown.
	public let first: Units
	/// The previous word, in lower case, `start` or `break`.
	public let second: Units
	/// The letters of the word being typed, as typed; empty after a space.
	public let typed: Units
	/// The words of the text before, in lower case, the last one last: they tell the language.
	public let earlier: [Units]
	/// How many of these stand before the current stretch of words, and the mark that opened it.
	private let cut: Int
	private let opening: Units
	/// Whether the next word takes a capital: not each start does, « : » and « … » are followed by small letters.
	public let takesCapital: Bool

	init(
		_ first: Units, _ second: Units, _ typed: Units, _ read: Earlier? = nil, third: Units = [], takesCapital: Bool = false
	) {
		self.third = third
		self.first = first
		self.second = second
		self.typed = typed
		earlier = read?.words ?? []
		cut = read?.cut ?? 0
		opening = read?.opening ?? second
		self.takesCapital = takesCapital
	}

	/// The words read so far, and where the current stretch of them begins.
	struct Earlier {
		var words: [Units] = []
		private(set) var cut = 0
		private(set) var opening = Context.start

		/// Opens a stretch of words after a mark.
		mutating func open(after mark: Units) { (cut, opening) = (words.count, mark) }
	}

	/// A word before the typed one, 0 for the previous one: `start` or `break` where the stretch of words begins, empty
	/// beyond it.
	func back(_ at: Int) -> Units {
		if earlier.isEmpty { return at == 0 ? second : at == 1 ? first : [] }
		let place = earlier.count - 1 - at
		return place >= cut ? earlier[place] : place == cut - 1 ? opening : []
	}

	/// What the languages written say about the signs inside a text.
	public struct Signs: Sendable {
		/// What stands before an apostrophe as a word of its own.
		let elisions: Set<Units>
		/// What a dot shortens without ending the sentence, in lower case and without its last dot: « etc », « p. ex ».
		public let shortened: Set<Units>

		/// Whether the dot at a place only shortens what stands before it.
		func isShortened(_ text: Units, at dot: Int) -> Bool {
			shortened.contains { head in
				let start = dot - head.count
				guard start >= 0, start == 0 || !Context.isLetterOrDigit(text[start - 1]) else { return false }
				return String(decoding: text[start..<dot], as: UTF16.self).lowercased().utf16.elementsEqual(head)
			}
		}
	}

	/// - Parameters:
	///   - before: The text before the cursor; its last hundred characters are enough.
	///   - signs: How the languages written use an apostrophe and a dot (`Rules.signs`).
	public init(before: String, signs: Signs, letters: Letters) {
		let text = Units(before.utf16)
		var earlier = Earlier()
		var oldest = Units()
		var older = Units()
		var previous = Context.start
		var capital = true
		var i = 0
		while i < text.count {
			let c = text[i]
			if Context.isLetter(c) {
				var end = i
				while end < text.count, Context.isInWord(text[end]) { end += 1 }
				var word = text[i..<end].map { $0 == Context.straightApostrophe ? Letters.apostrophe : $0 }
				i = end
				while let mark = word.firstIndex(of: Letters.apostrophe), mark > 0 {
					guard let head = letters.toLower(Units(word[..<mark])), signs.elisions.contains(head) else { break }
					oldest = older
					older = previous
					previous = head + [Letters.apostrophe]
					earlier.words.append(previous)
					capital = false
					word = Units(word[(mark + 1)...])
				}
				if end == text.count {
					self.init(oldest, older, previous, word, earlier, capital)
					return
				}
				capital = false
				if word.isEmpty { continue }
				let lower = letters.toLower(word)
				oldest = older
				older = previous
				previous = lower ?? Context.break
				if let lower { earlier.words.append(lower) } else { earlier.open(after: Context.break) }
				continue
			}
			if Context.sentenceEnds.contains(c) {
				older = []
				previous = c == Context.dot && signs.isShortened(text, at: i) ? Context.break : Context.start
				// « comme… nous a dit »: what follows an ellipsis may go on with the sentence.
				let isEllipsis = c == Context.ellipsis || (i > 0 && text[i - 1] == Context.dot)
				earlier.open(after: isEllipsis ? Context.break : previous)
			} else if Context.isDigit(c) || Context.breaks.contains(c) {
				older = []
				previous = Context.break
				earlier.open(after: previous)
			}
			capital = Context.isCapital(after: text, at: i, signs, was: capital)
			i += 1
		}
		self.init(oldest, older, previous, [], earlier, capital)
	}

	/// Whether a word takes a capital after the sign at a place. Spaces and the crossed signs change nothing; a French
	/// quote after « : » opens a sentence.
	private static func isCapital(after text: Units, at i: Int, _ signs: Signs, was: Bool) -> Bool {
		let c = text[i]
		if c == dot { return !(i >= 2 && text[i - 1] == dot && text[i - 2] == dot) && !signs.isShortened(text, at: i) }
		if capitalAfter.contains(c) { return true }
		if [c] == frenchQuote { return was || text[..<i].last { !isSpace($0) } == colon.first }
		return was && (isSpace(c) || crossed.contains(c))
	}

	private static func isSpace(_ c: UInt16) -> Bool { Unicode.Scalar(c)?.properties.isWhitespace ?? false }

	/// The place read in a text, where an older word counts only beside a known one.
	private init(_ oldest: Units, _ older: Units, _ previous: Units, _ typed: Units, _ earlier: Earlier, _ capital: Bool) {
		let first = Context.known(older, previous)
		self.init(first, previous, typed, earlier, third: first.isEmpty ? [] : Context.known(oldest, first), takesCapital: capital)
	}

	static func isLetter(_ c: UInt16) -> Bool {
		guard let scalar = Unicode.Scalar(c) else { return false }
		switch scalar.properties.generalCategory {
		case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: return true
		default: return false
		}
	}

	private static func isDigit(_ c: UInt16) -> Bool {
		Unicode.Scalar(c)?.properties.generalCategory == .decimalNumber
	}

	private static func isLetterOrDigit(_ c: UInt16) -> Bool { isLetter(c) || isDigit(c) }

	private static func isInWord(_ c: UInt16) -> Bool {
		isLetter(c) || c == straightApostrophe || c == Letters.apostrophe
	}

	/// The older word counts only beside a real previous word.
	private static func known(_ older: Units, _ previous: Units) -> Units {
		previous == start || previous == `break` ? [] : older
	}

	/// The context of the previous word, for another one in its place; what stood further away is forgotten. Asked when
	/// `followsWord`: something always stands before a word, if only the start of the text.
	var ofPrevious: Context { Context(third, first, []) }

	/// Whether a word stands before the one being typed, not a mark.
	var followsWord: Bool { Context.isLetter(second[0]) }

	/// Whether the next word starts a sentence.
	public var startsSentence: Bool { second == Context.start }
}
