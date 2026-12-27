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
	private static let straightApostrophe: UInt16 = 0x27

	/// The word before the previous one, in lower case; empty when unknown.
	public let first: Units
	/// The previous word, in lower case, `start` or `break`.
	public let second: Units
	/// The letters of the word being typed, as typed; empty after a space.
	public let typed: Units
	/// The words of the text before, in lower case, the last one last: they tell the language.
	public let earlier: [Units]

	init(_ first: Units, _ second: Units, _ typed: Units, _ earlier: [Units] = []) {
		self.first = first
		self.second = second
		self.typed = typed
		self.earlier = earlier
	}

	/// - Parameters:
	///   - before: The text before the cursor; its last hundred characters are enough.
	///   - elisions: What stands before an apostrophe as a word of its own.
	public init(before: String, elisions: Set<Units>, letters: Letters) {
		let text = Units(before.utf16)
		var earlier: [Units] = []
		var older = Units()
		var previous = Context.start
		var i = 0
		while i < text.count {
			let c = text[i]
			if Context.isLetter(c) {
				var end = i
				while end < text.count, Context.isInWord(text[end]) { end += 1 }
				var word = text[i..<end].map { $0 == Context.straightApostrophe ? Letters.apostrophe : $0 }
				i = end
				while let mark = word.firstIndex(of: Letters.apostrophe), mark > 0 {
					guard let head = letters.toLower(Units(word[..<mark])), elisions.contains(head) else { break }
					older = previous
					previous = head + [Letters.apostrophe]
					earlier.append(previous)
					word = Units(word[(mark + 1)...])
				}
				if end == text.count {
					self.init(Context.known(older, previous), previous, word, earlier)
					return
				}
				if word.isEmpty { continue }
				let lower = letters.toLower(word)
				older = previous
				previous = lower ?? Context.break
				if let lower { earlier.append(lower) }
				continue
			}
			if Context.sentenceEnds.contains(c) {
				older = []
				previous = Context.start
			} else if Context.isDigit(c) || Context.breaks.contains(c) {
				older = []
				previous = Context.break
			}
			i += 1
		}
		self.init(Context.known(older, previous), previous, [], earlier)
	}

	private static func isLetter(_ c: UInt16) -> Bool {
		guard let scalar = Unicode.Scalar(c) else { return false }
		switch scalar.properties.generalCategory {
		case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: return true
		default: return false
		}
	}

	private static func isDigit(_ c: UInt16) -> Bool {
		Unicode.Scalar(c)?.properties.generalCategory == .decimalNumber
	}

	private static func isInWord(_ c: UInt16) -> Bool {
		isLetter(c) || c == straightApostrophe || c == Letters.apostrophe
	}

	/// The older word counts only beside a real previous word.
	private static func known(_ older: Units, _ previous: Units) -> Units {
		previous == start || previous == `break` ? [] : older
	}

	/// Whether the next word starts a sentence.
	public var startsSentence: Bool { second == Context.start }
}
