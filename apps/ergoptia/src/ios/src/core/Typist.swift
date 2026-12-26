// apps/ergoptia/src/ios/src/core/Typist.swift

/// The text being written, as an app lets a keyboard see and change it.
public protocol TextTarget: AnyObject {
	/// What stands before the cursor, as far as the app shows it.
	var before: String { get }
	/// What stands after the cursor, as far as the app shows it.
	var after: String { get }
	func insert(_ text: String)
	/// Removes one character as a reader counts them, whatever its size in memory.
	func deleteBackward()
}

/// Something the bar offers in one tap.
public struct Tip: Equatable, Sendable {
	public enum Kind: Equatable, Sendable {
		/// A hotstring, with what is left to type for it to be written.
		case hotstring(left: String)
		case word
		/// What the end of the word will write by itself.
		case correction
		/// Keeps the word as it was typed.
		case keep
	}

	public let label: String
	public let kind: Kind
	/// The characters before the cursor it replaces.
	let removed: String
}

/// Turns keys into text: dead keys, hotstrings, corrections, what Backspace
/// takes back, and what the bar offers. Knows nothing of the screen.
public final class Typist {
	/// What the user chose, and what the field allows.
	public struct Options: Sendable {
		public enum Correction: String, Sendable {
			case auto, offer, off
		}

		public var correction = Correction.auto
		public var tips = 3
		public var hasSpaceAfterTip = true
		public var pointsOnDoubleSpace = true
		public var undoes = true
		public var learns = true
		/// Whether the field takes sentences: neither an address, nor a code.
		public var takesWords = true

		public init() {}
	}

	private struct Change {
		let insert: String
		let restore: String
		/// The word a correction replaced.
		let corrected: String?
	}

	/// What ends a word to correct; an apostrophe joins it to the next one.
	private static let ends = Set(" .,;:!?…)»\u{00A0}\u{202F}\n".unicodeScalars.map(String.init))
	/// What may stand before a word: anything else makes it a part of a code or of an address.
	private static let leads = Set("'’-(«“\"\u{00A0}\u{202F}".unicodeScalars)
	/// The signs that stay inside a word being learned.
	private static let joins = Set("'’-_@★".unicodeScalars)

	public var layout: Layout
	public var options = Options()
	/// The dead key that waits for its letter.
	public private(set) var deadKey: String?
	private let hotstrings: Hotstrings
	private let words: WordService?
	private weak var target: TextTarget?
	private var last: Change?
	/// The words given back by Backspace in this field: never corrected twice.
	private var refused = Set<String>()

	public init(layout: Layout, hotstrings: Hotstrings, words: WordService?, target: TextTarget) {
		self.layout = layout
		self.hotstrings = hotstrings
		self.words = words
		self.target = target
	}

	/// Another field, or another place in it: nothing before can be taken back.
	public func startField() {
		refused = []
		moved()
		deadKey = nil
	}

	/// The cursor moved without a key of ours.
	public func moved() {
		last = nil
		words?.lift()
	}

	/// The line before the cursor: a hotstring never reaches over the start of a line.
	private var line: String {
		guard let before = target?.before else { return "" }
		return before.lastIndex(of: "\n").map { String(before[before.index(after: $0)...]) } ?? before
	}

	/// The end of the text without a space: what a hotstring begins with.
	private var token: String {
		let scalars = line.unicodeScalars
		return String(scalars.suffix(from: scalars.lastIndex { $0.isWhitespace || $0.isNoBreak }.map(scalars.index(after:))
			?? scalars.startIndex))
	}

	/// Replaces the end of the text.
	/// - Parameter remove: The UTF-16 units to remove; the app removes whole characters.
	private func put(_ remove: Int, _ text: String) {
		guard let target else { return }
		var left = remove
		var text = text
		for character in target.before.reversed() where left > 0 {
			target.deleteBackward()
			left -= character.utf16.count
			// The app removed more than the end that is replaced: its beginning goes back.
			if left < 0, !text.isEmpty { text = String(decoding: character.utf16.prefix(-left), as: UTF16.self) + text }
		}
		if !text.isEmpty { target.insert(text) }
	}

	// ======= Keys =======

	/// Writes what a key gives, through the dead key that waits for it.
	/// - Parameter touch: Where the finger fell, in key widths, when it says something of the letter meant.
	public func type(_ value: String, touch: (x: Float, y: Float)? = nil) {
		var value = value
		if let touch, deadKey == nil { words?.touch(value, x: touch.x, y: touch.y) } else { words?.lift() }
		if let waiting = deadKey {
			deadKey = nil
			value = layout.combined(value, after: waiting)
		}
		if let name = Layout.deadKey(value) {
			deadKey = name
			return
		}
		for scalar in value.unicodeScalars { type(one: String(scalar)) }
	}

	private func type(one key: String) {
		let line = line
		if options.takesWords {
			if let edit = hotstrings.match(line, key) {
				put(edit.remove, edit.insert)
				last = Change(insert: edit.insert, restore: edit.restore, corrected: nil)
				return
			}
			if correct(line, key) { return }
			learn(line, endedBy: key)
		}
		last = nil
		let scalars = line.unicodeScalars
		if key == " ", options.pointsOnDoubleSpace, options.takesWords, scalars.last == " ",
			scalars.dropLast().last?.isLetterOrDigit == true
		{
			put(1, ". ")
		} else if key == Hotstrings.magic, options.takesWords, let letter = scalars.last, letter.isLetterOrDigit {
			// The star repeats the letter before it when it ends no abbreviation.
			put(0, String(letter))
		} else {
			put(0, key)
		}
	}

	/// Ends the line, or sends what the field holds: iOS makes both of a new line.
	public func enter() {
		words?.lift()
		type(one: "\n")
	}

	/// Backspace: just after a replacement, it takes it back.
	public func back() {
		deadKey = nil
		if let change = last, options.undoes, line.hasSuffix(change.insert.split(separator: "\n").last ?? "") {
			put(change.insert.utf16.count, change.restore)
			if let word = change.corrected { refuse(word) }
		} else {
			words?.erase()
			put(1, "")
		}
		last = nil
	}

	/// Takes back the last replacement, whatever stands before the cursor of the next key.
	/// iOS gives a keyboard no way to the undo of the app.
	public func undo() {
		if last != nil { back() }
	}

	/// Removes the word before the cursor.
	public func backWord() {
		moved()
		let scalars = Array(line.unicodeScalars)
		guard !scalars.isEmpty else { return put(1, "") }
		var from = scalars.count
		while from > 0, scalars[from - 1].isWhitespace { from -= 1 }
		let end = from
		while from > 0, scalars[from - 1].isLetterOrDigit { from -= 1 }
		if from == end { while from > 0, !scalars[from - 1].isLetterOrDigit, !scalars[from - 1].isWhitespace { from -= 1 } }
		put(scalars[from...].reduce(0) { $0 + UTF16.width($1) }, "")
	}

	// ======= Correction =======

	/// The word at the end of the text that may be corrected, or nil.
	private func doubtful(_ line: String) -> String? {
		guard let word = words?.word(line), !word.isEmpty, !refused.contains(word) else { return nil }
		if let before = line.unicodeScalars.dropLast(word.unicodeScalars.count).last, !before.isWhitespace,
			!Typist.leads.contains(before)
		{ return nil }
		return word
	}

	private func correct(_ line: String, _ key: String) -> Bool {
		guard options.correction == .auto, Typist.ends.contains(key), let word = doubtful(line),
			let good = words?.correct(line), !good.isSame(as: word)
		else { return false }
		put(word.utf16.count, good + key)
		if options.learns { words?.learn(String(line.unicodeScalars.dropLast(word.unicodeScalars.count)) + good) }
		last = Change(insert: good + key, restore: word + key, corrected: word)
		words?.lift()
		return true
	}

	private func learn(_ line: String, endedBy key: String) {
		guard options.learns, let end = key.unicodeScalars.first, !end.isLetterOrDigit, !Typist.joins.contains(end),
			line.unicodeScalars.last?.isLetter == true
		else { return }
		words?.learn(line)
	}

	/// Keeps a word as it was typed, from now on.
	private func refuse(_ word: String) {
		refused.insert(word)
		if options.learns { words?.keep(word) }
	}

	// ======= Bar =======

	/// What to offer now, the best first: what the end of the word will write, the hotstrings, then the words.
	public func tips() -> [Tip] {
		guard options.takesWords, options.tips > 0, deadKey == nil else { return [] }
		let line = line
		let token = token
		var out: [Tip] = []
		func offer(_ tip: Tip) {
			if !out.contains(where: { $0.label.isSame(as: tip.label) }) { out.append(tip) }
		}
		if options.correction != .off, let word = doubtful(line), let good = words?.correct(line), !good.isSame(as: word) {
			let isSure = options.correction == .auto
			offer(Tip(label: good, kind: isSure ? .correction : .word, removed: word))
			if isSure { offer(Tip(label: "« \(word) »", kind: .keep, removed: word)) }
		}
		for entry in hotstrings.suggest(token, max: options.tips) {
			guard let text = Hotstrings.output(entry, begun: token) else { continue }
			let left = String(entry.trigger.unicodeScalars.dropFirst(token.unicodeScalars.count))
			offer(Tip(label: text, kind: .hotstring(left: left), removed: token))
		}
		if let words {
			let typed = words.word(line)
			for word in words.suggest(line, max: options.tips) { offer(Tip(label: word, kind: .word, removed: typed)) }
		}
		return out
	}

	/// Writes what the bar offered.
	public func take(_ tip: Tip) {
		moved()
		if tip.kind == .keep { return refuse(tip.removed) }
		if options.learns, tip.kind == .word || tip.kind == .correction {
			words?.learn(String(line.unicodeScalars.dropLast(tip.removed.unicodeScalars.count)) + tip.label)
		}
		put(tip.removed.utf16.count, options.hasSpaceAfterTip ? tip.label + " " : tip.label)
	}

	/// The letters expected next, each with its share.
	public func nextLetters() -> [String: Float] {
		options.takesWords && deadKey == nil ? words?.nextLetters(line) ?? [:] : [:]
	}
}
