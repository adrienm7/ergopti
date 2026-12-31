// apps/ergoptia/src/ios/src/core/Eraser.swift

/// Backspace beyond one letter: how fast it repeats, when it goes on by words, and the finger that slides from it, which
/// removes one word more at each step to the left and gives them back on its way to the right (Eraser.java).
public struct Eraser: Sendable {
	/// How far a finger goes for each word, in points.
	public static let step = Double(Tuning.Eraser.step)
	/// The wait before a held key acts again for the first time, in seconds.
	public static let first = seconds(Tuning.Eraser.firstMs)
	/// The wait between two letters, at first then once the finger clearly stays, and between two words, in seconds.
	private static let (slow, fast, word) = (
		seconds(Tuning.Eraser.slowMs), seconds(Tuning.Eraser.fastMs), seconds(Tuning.Eraser.wordMs)
	)
	/// What a slide may remove at most: nobody means more.
	private static let most = Tuning.Eraser.most
	/// The longest text the key removes before the finger slides, in characters.
	private static let mostGone = Tuning.Eraser.mostGone

	/// How fast the key goes, 1 being the usual pace.
	private let speed: Double
	/// After how many milliseconds the words go, or nil when only letters do.
	private let wordsAfter: Int?

	/// The text before the key took its first letter.
	private var landed = ""
	/// All the text the slide started from, and how much of it is still in the field; nil while nothing slid.
	private var slid: (text: [Character], kept: Int)?

	public init(_ settings: Settings) {
		speed = Double(settings.number("backSpeed")) / 100
		wordsAfter = settings.flag("backWords") ? settings.number("backWordsAfter") : nil
	}

	private static func seconds(_ milliseconds: Int) -> Double { Double(milliseconds) / 1000 }

	// ======= Held =======

	/// Whether a key held for so many seconds removes a word this time.
	public func takesWord(_ kind: KeyKind, held: Double) -> Bool { kind == .back && left(held).map { $0 <= 0 } ?? false }

	/// The time before the words, in whole milliseconds: a sum of waits falls beside it by a hair.
	private func left(_ held: Double) -> Int? { wordsAfter.map { $0 - Int((held * 1000).rounded()) } }

	/// How long a held key waits before it acts again, in seconds.
	/// - Parameters:
	///   - times: How many times it already did.
	///   - held: For how many seconds it is down.
	///   - tookWord: Whether a word just went. A field that shows no text gives one letter instead, and keeps their pace.
	public func wait(_ kind: KeyKind, after times: Int, held: Double, tookWord: Bool) -> Double {
		let isFast = times > Tuning.Eraser.fastAfter || takesWord(kind, held: held)
		let usual = tookWord ? Eraser.word : isFast ? Eraser.fast : Eraser.slow
		guard kind == .back else { return usual }
		// The words come when they were asked for, not at the letter after.
		guard let left = left(held), left > 0 else { return usual / speed }
		return min(usual / speed, Eraser.seconds(left))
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
