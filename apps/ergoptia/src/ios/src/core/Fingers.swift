// apps/ergoptia/src/ios/src/core/Fingers.swift

import ErgoptiDictionary

/// Where the fingers fell on the word being typed and on the last ones, in key widths: what they missed tells which letter
/// was meant.
struct Fingers {
	/// A touch on Shift or Backspace, near the edge of its key: it may have been for the letter beside.
	fileprivate struct Slip {
		/// How many letters stood before it.
		var after: Int
		let x, y: Float
		/// The letter that Backspace took away.
		let erased: Units
	}

	/// Where they fell for one word.
	struct Fell {
		/// One touch for each letter; nil when the word was not typed letter by letter on the keys.
		var touches: [WordEngine.Touch]?
		fileprivate var slips: [Slip] = []

		var strays: [Stray] { slips.map { Stray(at: $0.after, x: $0.x, y: $0.y, erased: $0.erased) } }

		/// The word without the capital that a Shift nobody meant gave inside it: « boJour » lacks its « n ».
		func meant(_ word: Units) -> Units {
			var word = word
			for slip in slips where slip.erased.isEmpty && slip.after < word.count {
				let small = String(decoding: [word[slip.after]], as: UTF16.self).lowercased().utf16
				if small.count == 1 { word[slip.after] = small.first! }
			}
			return word
		}
	}

	/// A longer word is none.
	private static let longest = 40
	private static let mostEarlier = 4

	private var letters: Units = []
	private var touches: [WordEngine.Touch] = []
	private var slips: [Slip] = []
	/// Whether the key before was Backspace too.
	private var isErasing = false
	/// The last words, which the next one may still correct, the last one first.
	private var earlier: [(word: Units, fell: Fell)] = []

	mutating func touch(_ letter: UInt16, x: Float, y: Float) {
		if letters.count == Fingers.longest { lift() }
		isErasing = false
		letters.append(letter)
		touches.append(.init(x: x, y: y))
	}

	/// The last letter was erased.
	/// - Parameter edge: Where the finger fell when it was near the edge of its key.
	mutating func erase(edge: (x: Float, y: Float)? = nil) {
		let isAgain = isErasing
		isErasing = true
		let left = letters.count - 1
		// Erased twice, it was meant; and what stood after the letters that remain is gone.
		slips.removeAll { isAgain || $0.after > left }
		guard left >= 0 else { return }
		if let edge, left > 0, !isAgain { slips.append(Slip(after: left, x: edge.x, y: edge.y, erased: [letters[left]])) }
		letters.removeLast()
		touches.removeLast()
	}

	/// Shift was tapped near the edge of its key.
	mutating func slip(x: Float, y: Float) {
		if letters.isEmpty { return }
		// Tapped again at once, it was meant, or taken back.
		if slips.last?.after == letters.count { slips.removeLast() } else {
			slips.append(Slip(after: letters.count, x: x, y: y, erased: []))
		}
	}

	/// The next letters begin another word.
	mutating func lift() {
		if !letters.isEmpty { earlier = Array(([(letters, fell(letters))] + earlier).prefix(Fingers.mostEarlier)) }
		(letters, touches, slips, isErasing) = ([], [], [], false)
	}

	/// Where they fell for the word being typed.
	func fell(_ word: Units) -> Fell {
		let from = letters.count - word.count
		guard !word.isEmpty, from >= 0, letters[from...].elementsEqual(word) else { return Fell() }
		let own = slips.filter { $0.after > from }.map { slip in
			var slip = slip
			slip.after -= from
			return slip
		}
		return Fell(touches: Array(touches[from...]), slips: own)
	}

	/// Where they fell for a word that had ended.
	func fellBefore(_ word: Units) -> Fell { earlier.first { $0.word == word }?.fell ?? Fell() }
}
