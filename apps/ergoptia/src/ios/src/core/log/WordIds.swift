// apps/ergoptia/src/ios/src/core/log/WordIds.swift

/// The number of the word that each character belongs to, for the detailed logs: a letter erased and the one typed in its
/// place have the same, even once the whole word was erased. It knows the text near the cursor alone, as it was written.
struct WordIds {
	private var text: [(word: Int, isLetter: Bool)] = []
	/// What was erased, the leftmost last: what is typed next takes their places.
	private var erased: [(word: Int, isLetter: Bool)] = []
	private var count = 0

	private static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
		scalar.properties.isAlphabetic || ["'", "’", "-"].contains(scalar)
	}

	/// Another field, or a text that is not told: what stands before the cursor is unknown.
	mutating func forget() { (text, erased) = ([], []) }

	/// One character erased.
	/// - Returns: Its word, or 0 when it is unknown.
	@discardableResult mutating func erase() -> Int {
		guard let last = text.popLast() else { return 0 }
		erased.append(last)
		return last.word
	}

	/// A text written in the place of so many characters.
	/// - Returns: The word of its first one.
	mutating func write(_ gone: Int, _ written: String) -> Int {
		for _ in 0..<gone { erase() }
		let words = written.unicodeScalars.map { put(WordIds.isLetter($0)) }
		// A text put in the place of another one leaves nothing of it to type again.
		if gone > 0 { erased = [] }
		return words.first ?? text.last?.word ?? 0
	}

	private mutating func put(_ isLetter: Bool) -> Int {
		let before = erased.last.flatMap { $0.isLetter == isLetter ? $0 : nil }
		let word: Int
		if let last = text.last, last.isLetter {
			word = last.word
		} else if let before {
			word = before.word
		} else if let last = text.last, !isLetter {
			word = last.word
		} else {
			count += 1
			word = count
		}
		// A word that ends elsewhere than before: what followed is another text.
		if before != nil || isLetter { _ = erased.popLast() } else { erased = [] }
		text.append((word, isLetter))
		if text.count > Tuning.Logs.wordChars { text.removeFirst() }
		return word
	}
}
