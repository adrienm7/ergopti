// apps/ergoptia/src/ios/src/core/Eraser.swift

/// Backspace beyond one letter: how fast it repeats, when it goes on by words, and the finger that slides from it, which
/// removes one word more at each step to the left and gives them back on its way to the right (Eraser.java).
public struct Eraser: Sendable {
	/// How far a finger goes for each word, in points.
	public static let step = Double(Tuning.Eraser.step)
	/// The wait between two letters, at first then once the finger clearly stays, in seconds; after so many of them, words.
	private static let (slow, fast, word) = (0.075, 0.035, 0.17)
	private static let (fastAfter, wordsAfter) = (12, 30)
	/// What a slide may remove at most: nobody means more.
	private static let most = Tuning.Eraser.most
	/// The longest text the key removes before the finger slides, in characters.
	private static let mostGone = Tuning.Eraser.mostGone

	/// How fast the key goes, 1 being the usual pace.
	private let speed: Double
	private let hasWords: Bool

	/// The text before the key took its first letter.
	private var landed = ""
	/// All the text the slide started from, and how much of it is still in the field; nil while nothing slid.
	private var slid: (text: [Character], kept: Int)?

	public init(_ settings: Settings) {
		(speed, hasWords) = (Double(settings.number("backSpeed")) / 100, settings.flag("backWords"))
	}

	// ======= Held =======

	/// Whether a key that has already repeated so many times removes a word this time.
	public func takesWord(_ kind: KeyKind, after times: Int) -> Bool { kind == .back && hasWords && times >= Eraser.wordsAfter }

	/// How long a held key waits before it acts again, in seconds, when it already did so many times.
	public func wait(_ kind: KeyKind, after times: Int) -> Double {
		let usual = takesWord(kind, after: times) ? Eraser.word : times > Eraser.fastAfter ? Eraser.fast : Eraser.slow
		return kind == .back ? usual / speed : usual
	}

	// ======= Words =======

	/// Where the word that ends at a place begins, with the spaces after it; signs in a row go together.
	static func start(_ text: [Character], _ end: Int) -> Int {
		func isWord(_ i: Int) -> Bool { text[i].unicodeScalars.first!.isLetterOrDigit }
		var i = end
		while i > 0, text[i - 1].isWhitespace { i -= 1 }
		let last = i
		while i > 0, isWord(i - 1) { i -= 1 }
		if i == last { while i > 0, !isWord(i - 1), !text[i - 1].isWhitespace { i -= 1 } }
		return i
	}

	// ======= Slide =======

	/// A finger lands on the key, which is about to remove one letter of this text.
	mutating func lands(_ before: String) { (landed, slid) = (before, nil) }

	/// So many words are gone since the finger landed; none gives everything back, the first letter too.
	mutating func slides(_ words: Int, in target: TextTarget) {
		if slid == nil {
			let gone = Eraser.gone(from: landed, to: target.before)
			if !gone.isEmpty { target.insert(gone) }
			let text = Array(target.before.suffix(Eraser.most))
			slid = (text, text.count)
		}
		var (text, kept) = slid!
		func go(to place: Int) {
			if place < kept { for _ in place..<kept { target.deleteBackward() } } else if place > kept { target.insert(String(text[kept..<place])) }
			kept = place
		}
		var (to, left) = (text.count, words)
		while true {
			while left > 0, to > 0 { (to, left) = (Eraser.start(text, to), left - 1) }
			go(to: to)
			// An application shows a part of its text: what stands before appears once this part is gone.
			let more = left > 0 ? Array(target.before.suffix(Eraser.most - text.count)) : []
			if more.isEmpty { break }
			text = more + text
			(to, kept) = (more.count, more.count)
		}
		slid = (text, kept)
	}

	/// The finger left the key.
	/// - Returns: What the slide removed, which one Undo gives back.
	mutating func ends() -> String {
		defer { slid = nil }
		return slid.map { String($0.text[$0.kept...]) } ?? ""
	}

	/// What the key took before the finger slid. The application may have moved the beginning of what it shows: only the
	/// ends are compared.
	private static func gone(from landed: String, to now: String) -> String {
		if now.hasSuffix(landed) { return "" }
		for count in stride(from: 1, through: min(landed.count, mostGone), by: 1) {
			let rest = landed.dropLast(count)
			if rest.isEmpty ? now.isEmpty : now.hasSuffix(rest) { return String(landed.suffix(count)) }
		}
		return ""
	}
}
