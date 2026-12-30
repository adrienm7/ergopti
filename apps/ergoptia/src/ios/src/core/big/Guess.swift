// apps/ergoptia/src/ios/src/core/big/Guess.swift

import ErgoptiDictionary

/// The values of a layout that are several letters: a touch means any of them.
public enum Group {
	/// Comes before the letters of a key in a layout.
	private static let mark: Character = "\u{2}"

	public static func isOne(_ value: String?) -> Bool { value.map { $0.count > 1 && $0.first == mark } ?? false }

	/// The letters of a group, one by one.
	public static func letters(_ value: String) -> [String] { value.dropFirst().map(String.init) }

	/// How a group is drawn.
	static func drawn(_ value: String) -> String { letters(value).map(Casing.upper).joined(separator: " ") }
}

/// The word being written on keys of several letters: each touch means any letter of its key, and the words of the
/// dictionaries tell which. It only knows what the text holds: a cursor that moved, a text changed by anything else, and
/// the word before it is taken as it stands (Guess.java).
final class Guess {
	/// What the word is written with.
	protocol Host: AnyObject {
		/// The text before the cursor.
		var before: String { get }
		/// The words, or nil when they may not be used here: a password, an address.
		var search: KeySearch? { get }
		/// The words the keys may have meant at the end of a text.
		func found(_ before: String, count: Int) -> [KeySearch.Found]
		/// Replaces the end of the text.
		func write(_ removed: Int, _ text: String)
	}

	/// How many words are looked at for the bar.
	private static let most = Tuning.Guess.most
	/// The same key again within this time goes to its next letter, where no word is looked for, in seconds.
	private static let again = Double(Tuning.Guess.againMs) / 1000

	/// The big keys, which hold this word: they go together.
	private unowned let host: Host
	/// What each key meant, and whether it asked for a capital.
	private var keys: [(letters: String, isCapital: Bool)] = []
	/// What the keys wrote: while the text ends with it, they still stand for it.
	private(set) var shown = ""
	private var found: [KeySearch.Found] = []
	private var last: (key: String, at: Double)?
	private var turn = 0

	init(host: Host) { self.host = host }

	private var before: String { host.before }

	/// Whether the word at the cursor is still the one of the keys.
	var isLive: Bool {
		let before = before
		return !shown.isEmpty && before.hasSuffix(shown) && before.dropLast(shown.count).last?.isLetter != true
	}

	/// Takes a touch on a group, or a letter told for certain within a word already guessed; false leaves it to the usual keys.
	func takes(_ value: String, time: Double) -> Bool {
		let isGroup = Group.isOne(value)
		if !isGroup, value.count != 1 || value.first?.isLetter != true || !isLive { return false }
		guard let search = host.search else {
			if isGroup { spell(value, time) }
			return isGroup
		}
		if !isLive { begin(search) }
		add(search, isGroup ? String(value.dropFirst()) : value)
		write(search, kept: keys.count - 1)
		return true
	}

	/// The letters before the cursor are certain.
	private func begin(_ search: KeySearch) {
		search.clear()
		keys = []
		shown = String(before.reversed().prefix(while: \.isLetter).reversed())
		for letter in shown { add(search, String(letter)) }
	}

	private func add(_ search: KeySearch, _ letters: String) {
		let small = Casing.lower(letters)
		keys.append((small, small != letters))
		search.add(small)
	}

	/// Without words, the same key goes through its letters.
	private func spell(_ value: String, _ time: Double) {
		let letters = Group.letters(value)
		let key = Casing.lower(value)
		let isSame = last.map { $0.key == key && time - $0.at < Guess.again } ?? false
		turn = isSame ? (turn + 1) % letters.count : 0
		last = (key, time)
		host.write(isSame ? 1 : 0, letters[turn])
	}

	/// Writes the likeliest word of the keys, or what they show of a longer one.
	/// - Parameter kept: How many of the letters shown stay when no word begins with these keys.
	private func write(_ search: KeySearch, kept: Int) {
		found = host.found(String(before.dropLast(shown.count)), count: Guess.most)
		var text: String
		if let first = found.first {
			text = first.isWhole ? first.text : start(first.text)
		} else {
			// No word begins so: what stood there stays, and the key gives its first letter.
			text = String(Casing.lower(shown).prefix(kept))
			text += keys.dropFirst(text.count).map { String($0.letters.first!) }.joined()
		}
		text = cased(text)
		let removed = shown.count
		shown = text
		host.write(removed, text)
	}

	/// The beginning of a longer word, as many letters as there were keys.
	private func start(_ word: String) -> String {
		var left = keys.count
		return String(word.prefix { letter in
			if left == 0 { return false }
			if letter.isLetter { left -= 1 }
			return true
		})
	}

	/// With the capitals asked for: the first letter, or all of them.
	private func cased(_ word: String) -> String {
		guard keys.first?.isCapital == true else { return word }
		if keys.count > 1, keys.allSatisfy(\.isCapital) { return Casing.upper(word) }
		return Casing.upper(String(word.prefix(1))) + word.dropFirst()
	}

	/// Takes the last key back; false when the word is not of these keys.
	func back() -> Bool {
		guard isLive, let search = host.search, search.count == keys.count else { return false }
		search.remove()
		keys.removeLast()
		if keys.isEmpty {
			let removed = shown.count
			(shown, found) = ("", [])
			host.write(removed, "")
		} else {
			write(search, kept: keys.count)
		}
		return true
	}

	/// The field changed: the keys stand for nothing there.
	func clear() { (keys, shown, found, last) = ([], "", [], nil) }

	/// The words the bar offers for these keys, the one written first; none when they are no longer at the cursor.
	var words: [String] { isLive ? found.map { cased($0.text) } : [] }
}
