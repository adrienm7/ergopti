// apps/ergoptia/src/ios/src/core/Typist.swift

import Foundation

/// The text being written, as an app lets a keyboard see and change it.
public protocol TextTarget: AnyObject {
	/// What stands before the cursor, as far as the app shows it.
	var before: String { get }
	/// What stands after the cursor, as far as the app shows it.
	var after: String { get }
	/// What the user selected, which the next text replaces; nil without a selection.
	var selected: String? { get }
	func insert(_ text: String)
	/// Removes one character as a reader counts them, whatever its size in memory.
	func deleteBackward()
	/// Moves the cursor by characters.
	func move(_ characters: Int)
}

/// Takes the keys of a keyboard that is only shown, and writes nowhere.
public final class NoText: TextTarget {
	/// No sentence begins there: the preview shows small letters.
	public let before = " "
	public let after = ""
	public let selected: String? = nil

	public init() {}

	public func insert(_ text: String) {}
	public func deleteBackward() {}
	public func move(_ characters: Int) {}
}

/// Something the bar offers in one tap.
public struct Tip: Equatable, Sendable {
	public enum Kind: Equatable, Sendable {
		/// A hotstring, with what is left to type for it to be written.
		case hotstring(left: String)
		case word
		/// A name of the contacts, which is not learned.
		case name
		/// What the end of the word will write by itself.
		case correction
		/// Keeps the word as it was typed.
		case keep
		/// Takes the place of the word around the cursor, which goes on after it.
		case instead(after: String)
		/// An emoji that the word before the cursor names: it stands beside the word.
		case emoji
		/// What else the word just drawn could be.
		case drawn
		/// An e-mail address typed before, or a domain for the one being typed.
		case address
		/// The result of the sum before the cursor.
		case sum
		/// What was just copied, or what it holds: the text to write, which the bar may show shorter.
		case copied(String)
		/// Not a text: refuses what was copied, which the bar offers no more.
		case refuse
		/// The text to write for the name being typed, which it takes the place of.
		case saved(String)
		/// The hotstring that would have written what was just typed: a tap only makes it leave.
		case lesson
		/// The selected text changed: the text to write in its place, which the label only names.
		case changed(String)
		/// Not a text: the way to a hotstring that writes this one, which is selected.
		case adds(String)
		/// Not a text: the way back to the digits of a field that takes only them.
		case pad
		/// Not a text either: the signals that wait on the big keys, and what they lead to.
		case signals
	}

	public let label: String
	public let kind: Kind
	/// The characters before the cursor it replaces.
	public let removed: String
	/// The key the user chose to end a word, when it writes this one.
	fileprivate(set) var taker: Typist.Options.Taker?
	/// Whether it is a private copy, which nothing keeps.
	var isPrivate = false
	/// Whether only its drawing is shown, after the words; its label is for a screen reader.
	public internal(set) var isSmall = false

	init(label: String, kind: Kind, removed: String) { (self.label, self.kind, self.removed) = (label, kind, removed) }

	/// The key that writes it right now, or nil when only a tap does.
	public var writer: Typist.Options.Taker? {
		switch kind {
		case .hotstring(left: Hotstrings.magic): return .star
		case .correction: return .space
		default: return taker
		}
	}

	/// The offers as the bar shows them: the small ones end it, where no word pushes them out of sight.
	public static func ordered(_ tips: [Tip]) -> [Tip] { tips.filter { !$0.isSmall } + tips.filter(\.isSmall) }

	/// Whether it is never cut: half a code is no use.
	public var isWhole: Bool {
		if case .copied(let text) = kind { return Clips.code(in: text) == text }
		return false
	}

	/// The label in two: what is typed already, then what the key adds, which the bar shows in gray. Nothing is left for the
	/// second part unless a key ends the word, nor when the label is not the letters typed and more.
	public var parts: (typed: String, left: String) { taker == nil ? (label, "") : Tip.split(label, typed: removed) }

	static func split(_ label: String, typed: String) -> (typed: String, left: String) {
		let typed = Tip.bare(typed)
		guard !typed.isEmpty else { return (label, "") }
		var end = label.startIndex
		var read = ""
		while read.count < typed.count, end < label.endIndex {
			read += Tip.bare(String(label[end]))
			end = label.index(after: end)
		}
		return read == typed ? (String(label[..<end]), String(label[end...])) : (label, "")
	}

	/// Letters without their case and their accents, as who types in a hurry leaves them.
	private static func bare(_ text: String) -> String {
		text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacing("œ", with: "oe").replacing("æ", with: "ae")
	}

	/// The hotstring the star writes right now, for a screen reader to say it, unless it was already offered.
	public static func announced(in tips: [Tip], after shown: [Tip]) -> Tip? {
		tips.first { $0.kind == .hotstring(left: Hotstrings.magic) }.flatMap { shown.contains($0) ? nil : $0 }
	}

	/// What a screen reader says of it.
	/// - Parameter star: The name of the magic key.
	public func spoken(star: String) -> String { Texts.Hotstrings.offered.with("key", star).with("text", label) }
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
		/// What writes the first learned word that the letters begin, besides a tap on it.
		public enum Taker: String, Sendable {
			case tap, star, space

			/// What the key writes, nil for a tap.
			var key: String? {
				switch self {
				case .tap: return nil
				case .star: return Hotstrings.magic
				case .space: return " "
				}
			}

			/// Nil for a key that never ends a word.
			init?(key: String) {
				guard let taker = [Taker.star, .space].first(where: { $0.key == key }) else { return nil }
				self = taker
			}
		}

		/// Whether Enter corrects the word before it, which an application then sends.
		public var correctsBeforeEnter = true
		public var tips = 3
		public var taker = Taker.tap
		/// Whether the bar offers the next word once one is finished.
		public var offersNext = true
		public var hasSpaceAfterTip = true
		/// Whether a space follows a hotstring that the star wrote.
		public var hasSpaceAfterStar = true
		/// Whether a space may be written by itself in this field.
		public var takesSpaces = true
		/// The groups of signs that go around a selected text instead of replacing it.
		public var wraps = Set<String>()
		public var pointsOnDoubleSpace = true
		public var undoes = true
		/// Whether Backspace just after a drawn word removes the whole of it.
		public var erasesDrawn = true
		public var learns = true
		public var sums = true
		/// Whether Shift changes the case of the word at the cursor.
		public var recases = true
		/// What parts the decimals of a result, when the sum has none.
		public var decimalSeparator = Locale.current.decimalSeparator ?? "."
		/// Whether an address is recognized: no capital at its start, nothing corrected in it, and those typed before offered.
		public var knowsAddresses = true
		public var learnsAddresses = true
		/// Whether the field takes an e-mail address.
		public var isAddress = false
		/// Whether words are guessed, which the keyboard gives up while the battery is low.
		public var guesses = true
		/// Whether the field takes sentences: neither an address, nor a code.
		public var takesWords = true
		/// Whether the field takes text that may be corrected, learned or drawn: one of code asks to be left alone.
		public var isProse = true
		/// Whether hotstrings are written in code too; the star always writes them.
		public var expandsCode = true
		/// Whether the bar shows the hotstring that would have written the word just typed in full.
		public var teaches = false
		/// Whether a no-break space ties a unit to its number, and a French sign to its word.
		public var (tiesUnits, tiesSigns) = (false, false)
		/// Whether a word whose letters came one by one, slowly, is left as it is.
		public var trustsSlow = false
		/// Whether the bar offers changes of a selected text.
		public var changesSelection = true
		/// Whether the last two words are offered as the one they make.
		public var offersWhole = false
		/// Whether the field is for a search: what is looked for has no period of its own.
		public var isSearch = false
		/// Whether the user asked for the text to stay as it is typed: what the star writes and what the bar offers remain.
		public var isQuiet = false

		public init() {}
	}

	private struct Change {
		let insert: String
		let restore: String
		/// What a correction made of the last words.
		let mend: [Part]?
		/// Whether it is only the space of a sign.
		var isSpace = false

		/// The same change, once the space of a sign changed its end.
		func ended(with edit: SignSpaces.Edit) -> Change {
			let text = String(decoding: insert.utf16.dropLast(edit.erase.utf16.count), as: UTF16.self) + edit.insert
			return Change(insert: text, restore: restore, mend: mend, isSpace: isSpace)
		}
	}

	/// A word of the end of the text: what stands there, what the keys typed, and what it becomes.
	private struct Part {
		/// What leads to it without a space: « j’ », or nothing.
		let lead: String
		let stood: String
		let typed: String
		let good: String

		var isChanged: Bool { !good.isSame(as: stood) }
		/// Whether it was two words that a space had cut.
		var isJoined: Bool { typed.contains(" ") }
	}

	/// What the last words of a text become.
	private struct Mend {
		/// In their order.
		var parts: [Part] = []
		/// How many of the words that had ended are among them.
		var again = 0
	}

	/// The words that stay before the emojis and the unfinished hotstrings.
	private static let ahead = Tuning.Typist.ahead
	/// The most emojis offered with words.
	private static let emojis = Tuning.Typist.emojis
	/// The most names offered with words.
	private static let mostNames = Tuning.Typist.mostNames
	/// How many other words to offer for the one the cursor stands in, for each suggestion the user wants.
	private static let alternatives = Tuning.Typist.alternatives
	/// How many words are judged again: each time one changes, it tells more about the one before.
	private static let again = Tuning.Typist.again

	/// How many of the words expected after another one are likely there.
	private static let likely = Tuning.Typist.likely

	/// What ends the sentence of a word, and what only cuts it: both tell what the word was.
	private static let closes = Set(".;:!?…\n".unicodeScalars.map(String.init))
	private static let cuts = Set([",", ")", "»"])
	/// A space comes before some of them in French.
	private static let spaces = Set([" ", "\u{00A0}", "\u{202F}"])
	/// What ends a word to correct; an apostrophe joins it to the next one.
	private static let ends = closes.union(cuts).union(spaces)
	/// What may stand before a word: anything else makes it a part of a code or of an address.
	private static let leads = Set("'’-(«“\"\u{00A0}\u{202F}".unicodeScalars)
	/// The signs a word may hold.
	private static let inside = Set("'’-".unicodeScalars)
	/// The signs that stay inside a word being learned.
	private static let joins = Set("'’-_@★".unicodeScalars)

	public var layout: Layout
	public var options = Options()
	/// The dead key that waits for its letter.
	public private(set) var deadKey: String?
	var hotstrings: Hotstrings { didSet { lessons = Lessons(hotstrings) } }
	let words: WordService?
	let rules: TypingRules
	private weak var target: TextTarget?
	/// The signs that go around a selection.
	let wraps: Wraps
	private var last: Change?
	/// The last replacement once it was taken back, until something else is written.
	private var undone: Change?
	private let spaces: AutomaticSpace
	/// The spaces beside the signs of French.
	private var signs = SignSpaces()
	/// Whether the space before the cursor was written by itself: the next key decides whether it stays.
	private var hasOwnSpace = false
	/// The line up to the sign that took our space, while the next key may make a face of it; or nil.
	private var faced: String?
	/// The capitals of this field.
	var capitals: Capitals
	/// The last text a letter was erased from, and how many times: typed back twice, it is meant.
	private var erased = (from: "", times: 0)
	private static let insists = Tuning.Typist.insists
	/// What a slide from Backspace removed, which one Undo gives back until something else is written.
	private var slid = ""
	/// The word just drawn, and what else the trace could be; nil once the text went on.
	private var drawn: (word: String, others: [String])?
	/// A selection whose case just changed. iOS lets no keyboard select it again: the next tap finds it before the cursor.
	private var recased: String?
	/// A longer selection is no word, and may be a whole page.
	private static let mostRecased = Tuning.Typist.casedMost
	/// When the last letters came, in seconds, while nothing else was typed between them.
	private var pace: [Double] = []
	/// The words given back by Backspace in this field: never corrected twice.
	private var refused = Set<String>()
	/// What a correction wrote in this field, with what was typed.
	private var mended: [String: String] = [:]
	/// The word the last key corrected, as it was typed and as it is now.
	private(set) var corrected: (typed: String, good: String)?
	private lazy var lessons = Lessons(hotstrings)
	/// The hotstring that would have written the word just ended, until the next key.
	private var lesson: Hotstrings.Entry?
	/// The words just ended by the keys, the last one first: the next ones may still tell more about them.
	private var ended: [Part] = []
	/// The emojis a word names, the usual ones first; nil while emojis are not offered.
	public var emojisNamed: ((String, Int) -> [String])?
	/// The addresses typed before; nil while nothing holds them.
	public var addresses: Addresses?
	/// The address being typed, which nothing ended yet.
	private var address = ""
	/// The names of the contacts, none while the user does not want them.
	public var names = Names()
	/// What counts the keys; nil while the user does not want it.
	public var counter: TypingCounter?
	/// How many characters were written and removed since a key or an offer began its work.
	private var changed = (written: 0, removed: 0)

	public init(
		layout: Layout, hotstrings: Hotstrings, spaces: AutomaticSpace, rules: TypingRules, words: WordService?, wraps: Wraps = Wraps(),
		target: TextTarget
	) {
		self.rules = rules
		self.wraps = wraps
		self.layout = layout
		self.hotstrings = hotstrings
		self.spaces = spaces
		self.words = words
		capitals = words?.capitals ?? Capitals(shortened: [], titles: [], openings: "")
		self.target = target
	}

	/// Another field, or another place in it: nothing before can be taken back.
	public func startField() {
		isBegun = false
		leave()
		refused = []
		mended = [:]
		ended = []
		erased = ("", 0)
		capitals.forget()
		moved()
		deadKey = nil
	}

	/// The field is left: an address that nothing ended is whole.
	public func leave() {
		if options.learnsAddresses, options.knowsAddresses, !address.isEmpty { addresses?.learn(address) }
		address = ""
	}

	/// The cursor moved without a key of ours.
	public func moved() {
		signs.forget()
		(last, undone) = (nil, nil)
		(hasOwnSpace, faced, slid) = (false, nil, "")
		(recased, lesson) = (nil, nil)
		drawn = nil
		words?.lift()
	}

	/// Shift was pressed: changes the case of the selection, or of the word at the cursor once Shift is held. A tap in a
	/// word is for the next key, « ? » at its end.
	/// - Returns: Whether something changed, and Shift has nothing more to do.
	public func recase(isHeld: Bool) -> Bool {
		guard options.recases, options.takesWords, deadKey == nil, let target else { return false }
		// The cursor may have gone elsewhere since: iOS does not always tell.
		if let text = recased, !target.before.hasSuffix(text) { recased = nil }
		if let text = target.selected ?? recased, !text.isEmpty {
			let changed = Casing.next(text)
			let isSelected = target.selected != nil
			guard text.utf16.count <= Typist.mostRecased, !changed.isSame(as: text) else { return false }
			moved()
			put(isSelected ? 0 : text.utf16.count, changed)
			recased = changed
			return true
		}
		guard isHeld else { return false }
		let head = String(String.UnicodeScalarView(target.before.unicodeScalars.reversed().prefix(while: \.isLetter).reversed()))
		let tail = String(String.UnicodeScalarView(target.after.unicodeScalars.prefix(while: \.isLetter)))
		let change = Casing.change(for: head + tail)
		let changed = change(head + tail)
		if changed.isSame(as: head + tail) { return false }
		moved()
		target.move(tail.count)
		put((head + tail).utf16.count, changed)
		target.move(change(head).count - changed.count)
		return true
	}

	/// Whether a word is being written.
	public var isWriting: Bool { line.last.map { $0.isLetter || $0.isNumber } ?? false }

	/// The line before the cursor: a hotstring never reaches over the start of a line.
	var line: String {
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
	/// Whether a key or the bar wrote in this field since it was entered.
	public private(set) var isBegun = false

	private func put(_ remove: Int, _ text: String) {
		guard let target else { return }
		isBegun = true
		(changed.written, changed.removed) = (changed.written + text.unicodeScalars.count, changed.removed + remove)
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

	/// Puts a text in the place of the end of the line, for a way to write that reads its words again with each key.
	/// - Parameter isKey: Whether a key that writes asks for it, and not Backspace.
	func rewrite(_ end: String, _ text: String, isKey: Bool) {
		moved()
		isKey ? counted { put(end.utf16.count, text) } : put(end.utf16.count, text)
	}

	/// Counts what a key or an offer does. A key counts for one character: what it wrote besides, and what that took the
	/// place of, is the work of the keyboard.
	private func counted(isKey: Bool = true, _ work: () -> Void) {
		guard let counter else { return work() }
		if isKey { counter.key() }
		changed = (0, 0)
		work()
		let own = isKey ? 1 : 0
		if changed != (own, 0) { counter.wrote(changed.written, over: changed.removed + own) }
	}

	// ======= Keys =======

	/// Writes what a key gives, through the dead key that waits for it.
	/// - Parameters:
	///   - touch: Where the finger fell, in key widths, when it says something of the letter meant.
	///   - time: When, in seconds; nil for what no finger typed.
	public func type(_ value: String, touch: (x: Float, y: Float)? = nil, time: Double? = nil) {
		// What ends the word still asks how its letters came.
		let isPaced = time != nil && deadKey == nil && value.unicodeScalars.count == 1 && value.unicodeScalars.first!.isLetter
		if isPaced { pace = pace.suffix(rules.mostPaced - 1) + [time!] }
		defer { if !isPaced { pace = [] } }
		(recased, undone, corrected, lesson) = (nil, nil, nil, nil)
		(drawn, slid) = (nil, "")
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
		if wrap(with: value) {
			counter?.key()
			return
		}
		counted { for scalar in value.unicodeScalars { type(one: String(scalar)) } }
	}

	/// Puts a sign on both sides of the selected text. iOS lets no keyboard select it again: the cursor stays after it.
	private func wrap(with sign: String) -> Bool {
		guard !options.wraps.isEmpty, let text = target?.selected, text.utf16.count <= Typist.mostRecased,
			let wrapped = wraps.wrap(text, with: sign, groups: options.wraps)
		else { return false }
		moved()
		put(0, wrapped)
		return true
	}

	/// Writes one character through the hotstrings.
	private func write(_ key: String) {
		let sign = key.unicodeScalars.first!
		capitals.typed(sign, after: line)
		if goesOn(with: sign) || makesFace(with: sign) || unites(sign) { return }
		if keepsOwnSpace(before: key) {
			last = nil
			return
		}
		if writesAddress(key) { return }
		let line = line
		if options.takesWords {
			var edit = hotstrings.press(line, key).flatMap { isInside($0, key) ? nil : $0 }
			let spelled = edit.flatMap { spelling(line, key, $0) }
			// Who writes code may want only the hotstrings asked for.
			if !options.isProse, !options.expandsCode, key != Hotstrings.magic { edit = nil }
			// The word was given back: its hotstring would write it again.
			if spelled != nil, let words, refused.contains(words.word(line)) { edit = nil }
			if edit == nil, take(line, with: key) { return }
			if edit == nil { teach(line, endedBy: key) }
			if edit == nil || spelled != nil, correct(line, key) { return }
			if let edit {
				put(edit.remove, edit.insert)
				last = Change(insert: edit.insert, restore: edit.restore, mend: nil)
				if key == Hotstrings.magic, options.hasSpaceAfterStar { putOwnSpace() }
				return
			}
			learn(line, endedBy: key)
		}
		last = nil
		let scalars = line.unicodeScalars
		if key == " ", pointsHere, scalars.last == " ", scalars.dropLast().last?.isLetterOrDigit == true,
			!SiteName.endsInNumber(String(scalars.dropLast()))
		{
			put(1, ". ")
			last = Change(insert: ". ", restore: "  ", mend: nil)
		} else if key == Hotstrings.magic, options.takesWords, let letter = scalars.last, letter.isLetterOrDigit {
			// The star repeats the letter before it when it ends no abbreviation.
			put(0, String(letter))
		} else {
			put(0, key)
		}
	}

	/// Looks for the hotstring that would have written the word a key ends, but for one that a hotstring just wrote.
	private func teach(_ line: String, endedBy key: String) {
		guard options.teaches, options.isProse, key != Hotstrings.magic, let sign = key.unicodeScalars.first,
			!sign.isLetterOrDigit, !"'’-_@".contains(key), last.map({ !line.hasSuffix($0.insert) }) ?? true
		else { return }
		lesson = lessons.of(line)
	}

	/// Whether a space of the user may become one at which no line breaks.
	private var ties: Bool { options.takesSpaces && !options.isQuiet && target?.selected == nil && words != nil }

	/// Writes the no-break space of the unit that this key ends, where the user asked for it.
	/// - Returns: Whether the key is written too.
	private func unites(_ key: Unicode.Scalar) -> Bool {
		guard options.tiesUnits, ties, let unit = rules.unit(line, String(key)) else { return false }
		put(unit.removed.utf16.count, unit.text)
		(last, hasOwnSpace) = (nil, false)
		return true
	}

	/// Types one character, and settles the no-break space of the sign it is or follows, where the user asked for it.
	private func type(one key: String) {
		guard options.tiesSigns, ties, let words, let target else {
			signs.forget()
			return write(key)
		}
		let back = signs.settles(target.before, key.unicodeScalars.first!)
		if let back {
			put(back.erase.utf16.count, back.insert)
			last = last.flatMap { $0.isSpace ? nil : $0.ended(with: back) }
		}
		write(key)
		let text = target.before
		guard back == nil, text.hasSuffix(key), let edit = signs.after(text, words.spacing(of: line)) else { return }
		put(edit.erase.utf16.count, edit.insert)
		hasOwnSpace = false
		// What the sign made of the word before it comes back with the space.
		if let change = last, change.insert.hasSuffix(edit.erase) {
			last = change.ended(with: edit)
		} else {
			last = Change(insert: edit.insert, restore: edit.erase, mend: nil, isSpace: true)
		}
	}

	/// Whether two spaces are a period here: neither in a code, nor in what is looked for.
	private var pointsHere: Bool {
		options.pointsOnDoubleSpace && options.takesWords && options.takesSpaces && !options.isSearch && !options.isQuiet
	}

	// ======= Left as typed =======

	/// A letter right after the sign that ended a word: it was the name of a site, of a file or the start of an address, and
	/// what was typed comes back with it.
	private func goesOn(with key: Unicode.Scalar) -> Bool {
		guard let change = last, let sign = change.insert.unicodeScalars.last, change.restore.unicodeScalars.last == sign,
			SiteName.goesOn(after: sign, key), target?.selected == nil, stands(change)
		else { return false }
		for part in change.mend ?? [] { mended[part.good] = nil }
		put(change.insert.utf16.count, change.restore + String(key))
		(last, ended) = (nil, [])
		return true
	}

	/// A hotstring that would open inside the name of a site, of a file or of a user; the magic key is always meant.
	private func isInside(_ edit: Hotstrings.Edit, _ key: String) -> Bool {
		if key == Hotstrings.magic { return false }
		let token = token
		return options.isQuiet || (edit.remove < token.utf16.count && SiteName.has(token))
	}

	/// « hello » and « :) »: the colon that took the space was the eyes, and its space comes back.
	private func makesFace(with key: Unicode.Scalar) -> Bool {
		guard let line = faced else { return false }
		faced = nil
		guard line.isSame(as: self.line), spaces.endsFace(key), let eyes = line.unicodeScalars.last else { return false }
		last = nil
		put(1, " " + String(eyes) + String(key))
		return true
	}

	/// How a mistake is corrected in this text.
	private func correction(_ line: String) -> Options.Correction {
		if !options.isProse { return .off }
		guard options.correction == .auto else { return options.correction }
		return options.isQuiet || words?.fixes(line) == false ? .offer : .auto
	}

	// ======= Addresses =======

	/// Whether an address may be written here: a field of codes or of the address of a site takes none.
	private var takesAddresses: Bool { options.knowsAddresses && (options.takesWords || options.isAddress) }

	/// Whether the end of the text is the beginning of an address.
	private func isInAddress(_ token: String) -> Bool {
		options.isAddress || token.unicodeScalars.dropFirst().contains("@")
	}

	/// Writes a key inside an address, where nothing is replaced nor corrected.
	private func writesAddress(_ key: String) -> Bool {
		guard takesAddresses, key != Hotstrings.magic else { return false }
		let token = token
		if key == "@", !token.isEmpty {
			last = nil
			let small = Addresses.small(token)
			if small.isSame(as: token) { put(0, key) } else { put(token.utf16.count, small + key) }
			address = self.token
			return true
		}
		guard isInAddress(token) else { return false }
		last = nil
		put(0, key)
		if key == " " || key == "\n" { leave() } else { address = self.token }
		return true
	}

	/// The addresses that go on with what is typed.
	private func addressTips() -> [Tip] {
		guard takesAddresses, let addresses else { return [] }
		let token = token
		return addresses.starting(token, isField: options.isAddress, max: options.tips).map { Tip(label: $0, kind: .address, removed: token) }
	}

	/// Ends the word with the first learned one it begins, when the user chose this key for it.
	private func take(_ line: String, with key: String) -> Bool {
		guard let (typed, word) = taken(line, by: key), let taker = Options.Taker(key: key) else { return false }
		let end = taker == .space ? key : ""
		put(typed.utf16.count, word + end)
		last = Change(insert: word + end, restore: typed + end, mend: nil)
		return true
	}

	/// The word being typed, and the learned one that this key writes in its place.
	private func taken(_ line: String, by key: String) -> (typed: String, word: String)? {
		guard options.learns, let words, let taker = Options.Taker(key: key), taker == options.taker,
			!options.isQuiet || taker == .star
		else { return nil }
		let typed = words.word(line)
		// Space leaves a whole word alone.
		if taker == .space, words.knows(typed) { return nil }
		return words.learned(from: line).map { (typed, $0) }
	}

	/// The same as an offer, for the bar to show what the key will do; a hotstring of that key comes before it.
	private func takenTip(_ line: String) -> Tip? {
		guard let key = options.taker.key, let (typed, word) = taken(line, by: key), !typed.isEmpty,
			hotstrings.match(line, key).map({ isInside($0, key) }) ?? true
		else { return nil }
		var tip = Tip(label: word, kind: .word, removed: typed)
		tip.taker = options.taker
		return tip
	}

	/// Writes the space that follows a hotstring or a word of the bar, where one is missing.
	private func putOwnSpace() {
		guard let target, options.takesSpaces, !options.isQuiet, spaces.follows(line, before: target.after) else { return }
		put(0, " ")
		hasOwnSpace = true
	}

	/// Settles the space written by itself, now that a key follows it: some signs take it back.
	/// - Returns: Whether the key was that space, which is there already.
	private func keepsOwnSpace(before key: String) -> Bool {
		let line = line
		guard hasOwnSpace, line.last == " " else { return false }
		hasOwnSpace = false
		if key == " " { return true }
		if let sign = key.unicodeScalars.first, spaces.isTakenBack(by: sign, line, spacing: words?.spacing(of: line) ?? .none) {
			put(1, "")
			if spaces.isEyes(sign) { faced = String(line.dropLast()) + key }
		}
		return false
	}

	/// Shift was tapped by a finger that fell there, near its edge: it may have been for the letter beside.
	public func slip(x: Float, y: Float) { if deadKey == nil { words?.slip(x: x, y: y) } }

	/// Ends the line, or sends what the field holds: iOS makes both of a new line.
	public func enter() {
		(corrected, lesson) = (nil, nil)
		words?.lift()
		slid = ""
		counted { type(one: "\n") }
	}

	/// Whether the last Backspace took a replacement back.
	var hasUndone: Bool { undone != nil }

	/// Backspace: just after a replacement, it takes it back, once the space written after it is gone.
	/// - Parameter edge: Where the finger fell, in key widths, when it was near the edge of the key.
	public func back(edge: (x: Float, y: Float)? = nil) {
		counter?.key(erases: true)
		erase(edge: edge)
	}

	private func erase(edge: (x: Float, y: Float)? = nil) {
		(undone, corrected, lesson) = (nil, nil, nil)
		deadKey = nil
		(drawn, faced, slid) = (nil, nil, "")
		if hasOwnSpace, line.last == " " {
			hasOwnSpace = false
			return put(1, "")
		}
		if let change = last, options.undoes, stands(change) {
			put(change.insert.utf16.count, change.restore)
			_ = target.map { signs.undone($0.before) }
			if let mend = change.mend { refuse(mend) }
			last = nil
			undone = change
			return
		} else {
			signs.erased()
			let line = line
			erased = (line, line.isSame(as: erased.from) ? erased.times + 1 : 1)
			words?.erase(edge: edge)
			put(1, "")
		}
		if !address.isEmpty { address = isInAddress(token) ? token : "" }
		last = nil
	}

	/// Whether what a replacement wrote still ends the text. After a new line the app may show less, or have sent it all.
	private func stands(_ change: Change) -> Bool {
		if change.insert.hasSuffix("\n") { return target?.before.hasSuffix(change.insert) ?? false }
		return line.hasSuffix(change.insert.split(separator: "\n").last ?? "")
	}

	/// Takes back the last replacement, whatever stands before the cursor of the next key.
	/// iOS gives a keyboard no way to the undo of the app.
	public func undo() {
		if !slid.isEmpty {
			let text = slid
			moved()
			return put(0, text)
		}
		guard last != nil else { return }
		if hasOwnSpace { erase() }
		// The application may have sent the text since: a mere erasing is no undo.
		if let last, stands(last) { erase() }
	}

	/// Writes again the replacement just taken back.
	public func redo() {
		guard let change = undone, line.hasSuffix(change.restore.split(separator: "\n").last ?? "") else { return }
		moved()
		put(change.restore.utf16.count, change.insert)
		last = change
	}

	/// Erases the line up to the cursor, or from it, or the selection alone as on a Mac; Undo gives it back.
	public func eraseLine(toEnd: Bool) {
		guard let target else { return }
		counter?.key(erases: true)
		let gone = target.selected ?? (toEnd ? String(target.after.prefix(Jump.end.characters(before: "", after: target.after))) : line)
		if target.selected != nil {
			target.deleteBackward()
		} else {
			// The application may show the old text until it moved the cursor: what is gone was read before.
			if toEnd, !gone.isEmpty { target.move(gone.count) }
			for _ in gone { target.deleteBackward() }
		}
		slides(over: gone)
	}

	/// Removes the word before the cursor.
	public func backWord() {
		counter?.key(erases: true)
		moved()
		let text = Array(line)
		guard !text.isEmpty else { return put(1, "") }
		put(String(text[Eraser.start(text, text.count)...]).utf16.count, "")
	}

	/// A slide from Backspace removed this text.
	func slides(over text: String) {
		moved()
		slid = text
	}

	// ======= Names =======

	/// Whether this is a name and no word of a language: « Pierre » is both, and stays an ordinary word.
	private func isName(_ word: String) -> Bool { names.has(word) && words?.knows(word) == false }

	/// The names that begin like the word.
	private func named(_ typed: String) -> [Tip] {
		names.suggest(typed).lazy.filter { self.words?.knows($0) == false }.prefix(Typist.mostNames).map {
			Tip(label: $0, kind: .name, removed: typed)
		}
	}

	/// Learns the word that ends a text, but for a name: those stay with the contacts.
	private func learn(_ text: String) {
		guard options.learns, options.isProse, let words else { return }
		let word = words.word(text)
		if isName(word) { return }
		// The words before are learned with it: a name among them would be written down too.
		let before = text.unicodeScalars.dropLast(word.unicodeScalars.count)
		let isAfterName = lastWords(before).contains(where: isName)
		words.learn(isAfterName ? ", " + word : text)
	}

	/// The last two words of a text, whole and without what an apostrophe joins to them: « l’O’Brien » is also « O’Brien ».
	private func lastWords(_ text: String.UnicodeScalarView.SubSequence) -> [String] {
		text.split { !$0.isLetter && $0 != "'" && $0 != "’" }.suffix(2).flatMap { word in
			[String(word)] + word.indices.filter { !word[$0].isLetter }.map { String(word[word.index(after: $0)...]) }
		}
	}

	// ======= Correction =======

	/// The word at the end of the text that may be corrected, or nil.
	private func doubtful(_ line: String) -> String? {
		guard let word = words?.word(line), !word.isEmpty, !refused.contains(word), !isName(word), !isInsisted(line, word) else {
			return nil
		}
		if options.trustsSlow, rules.isSpelled(pace, letters: word.unicodeScalars.count) { return nil }
		if let before = line.unicodeScalars.dropLast(word.unicodeScalars.count).last, !before.isWhitespace,
			!Typist.leads.contains(before)
		{ return nil }
		return word
	}

	/// Whether the word that ends this text holds a letter the user erased and typed again, the same each time.
	private func isInsisted(_ line: String, _ word: String) -> Bool {
		erased.times >= Typist.insists && erased.from.utf16.count > line.utf16.count - word.utf16.count && line.hasPrefix(erased.from)
	}

	/// The word that a hotstring writes instead of the one that ends the text, when it does nothing else; or nil.
	private func spelling(_ line: String, _ key: String, _ edit: Hotstrings.Edit) -> String? {
		guard let word = words?.word(line), !word.isEmpty, edit.insert.hasSuffix(key), edit.restore.isSame(as: word + key) else {
			return nil
		}
		let text = edit.insert.dropLast(key.count)
		return !text.isEmpty && Typist.isLettered(String(text)) ? String(text) : nil
	}

	/// What stands before the last word since the last space, that word left out: « j’ », « ( » or nothing.
	private static func lead(_ text: String, _ word: String) -> String {
		let before = text.unicodeScalars.dropLast(word.unicodeScalars.count)
		return String(String.UnicodeScalarView(before.reversed().prefix { !$0.isWhitespace }.reversed()))
	}

	/// What the last words of a text become once the last one is finished, or nil when nothing changes.
	/// - Parameter next: What the sign that ends it tells.
	private func mend(_ line: String, _ next: WordService.Following) -> Mend? {
		guard correction(line) == .auto, let words else { return nil }
		if let missed = missed(line, before: 0, next, words) { return again(Mend(parts: [missed]), line, next) }
		let stood = words.word(line)
		if stood.isEmpty { return nil }
		if let whole = joined(line, next) { return again(Mend(parts: [whole], again: 1), line, next) }
		var good: String?
		var typed = stood
		if doubtful(line) != nil {
			good = words.correct(line, next: next)
			if let spelled = hotstrings.match(line, " ").flatMap({ spelling(line, " ", $0) }) {
				// A list of mistakes is surer than a guess, but the words around tell the accents better than a list does.
				let isAccents = words.isSameButAccents(spelled, stood)
				if good == nil || !isAccents { good = spelled }
				if !isAccents { typed = spelled }
			}
		}
		let last = Part(lead: Typist.lead(line, stood), stood: stood, typed: typed, good: good ?? stood)
		return again(Mend(parts: [last]), line, next).map { onward($0, line, next) }
	}

	/// Judges the last word once more when one before it changed, which tells more of it: « les voitures son rouge. » is
	/// « les voitures sont rouges. ».
	private func onward(_ mend: Mend, _ line: String, _ next: WordService.Following) -> Mend {
		guard let words, let last = mend.parts.last, !last.isChanged, last.typed.isSame(as: last.stood),
			mend.parts.dropLast().contains(where: \.isChanged)
		else { return mend }
		let from = mend.parts.map { $0.lead + $0.stood }.joined(separator: " ")
		let to = mend.parts.map { $0.lead + $0.good }.joined(separator: " ")
		let text = String(line.unicodeScalars.dropLast(from.unicodeScalars.count)) + to
		guard doubtful(text) != nil, let good = words.correct(text, next: next) else { return mend }
		var mend = mend
		mend.parts[mend.parts.count - 1] = Part(lead: last.lead, stood: last.stood, typed: last.typed, good: good)
		return mend
	}

	/// What stands since the last space, when a finger missed one of its letters for the sign or the digit beside it: « ;e
	/// suis » is « Je suis »; or nil.
	/// - Parameters:
	///   - count: How many words that had ended stand after that sign.
	///   - words: Those that judge it.
	private func missed(_ line: String, before count: Int, _ next: WordService.Following, _ words: WordService) -> Part? {
		let scalars = line.unicodeScalars
		let from = scalars.lastIndex { $0.isWhitespace && !$0.isNoBreak }.map(scalars.index(after:)) ?? scalars.startIndex
		let stood = String(scalars[from...])
		// French has a space before some signs, which nobody pressed.
		var typed = scalars[from...].first?.isNoBreak == true ? String(stood.unicodeScalars.dropFirst()) : stood
		// The sign ended a word, corrected at once: what the keys had written tells more.
		if let word = ended.dropFirst(count).first, typed.unicodeScalars.starts(with: word.good.unicodeScalars) {
			let rest = typed.unicodeScalars.dropFirst(word.good.unicodeScalars.count)
			if let sign = rest.first, !Typist.isLettered(String(sign)) { typed = word.typed + String(rest) }
		}
		guard !typed.isEmpty, !refused.contains(typed), let good = words.mended(String(scalars[..<from]), typed: typed, next: next) else {
			return nil
		}
		return Part(lead: "", stood: stood, typed: typed, good: good)
	}

	/// Whether a text is made of what a word may hold.
	private static func isLettered(_ text: String) -> Bool { text.unicodeScalars.allSatisfy { $0.isLetter || inside.contains($0) } }

	/// The last two words as the one that a space cut, « bon jour », when nothing else parts them; or nil.
	private func joined(_ line: String, _ next: WordService.Following) -> Part? {
		guard let words, let word = doubtful(line), Typist.lead(line, word).isEmpty, let first = ended.first,
			let left = Typist.parted(line, word), words.word(left).isSame(as: first.good), doubtful(left) != nil
		else { return nil }
		let start = String(left.unicodeScalars.dropLast(first.good.unicodeScalars.count))
		// « un pru de » was « un peu de », not « un prude »: the word corrected first already expects this one.
		if !first.good.isSame(as: first.typed), words.expects(word, after: start + first.good + " ", among: Typist.likely) {
			return nil
		}
		let typed = first.typed + " " + word
		guard !refused.contains(typed), !words.isParted(typed),
			let good = words.joined(start + typed, first: first.typed, next: next)
		else { return nil }
		return Part(lead: Typist.lead(left, first.good), stood: first.good + " " + word, typed: typed, good: good)
	}

	/// The text before its last words and the one space that parts them from the others; nil when it is not one.
	private static func parted(_ text: String, _ last: String) -> String? {
		let rest = text.unicodeScalars.dropLast(last.unicodeScalars.count)
		return rest.last == " " && rest.count > 1 ? String(rest.dropLast()) : nil
	}

	/// Judges the words that had ended, now that more is known of what follows them: `next` when no word does.
	/// A word left as it was is judged once more after a second word, and those before it no further.
	private func again(_ mend: Mend, _ line: String, _ next: WordService.Following) -> Mend? {
		guard let words else { return nil }
		var mend = mend
		var left = line
		var after = mend.parts.first
		var beyond = WordService.Following.open
		/// A word between two changed ones, or that nothing changes.
		var kept: Part?
		for (i, word) in ended.enumerated().dropFirst(mend.again) {
			var following = next
			if let after {
				guard let rest = Typist.parted(left, after.lead + after.stood) else { break }
				left = rest
				following = .word(after.lead.isEmpty ? after.good : after.lead)
			}
			guard words.word(left).isSame(as: word.good) else { break }
			var better = missed(left, before: i + 1, following, words)
			if better == nil {
				guard doubtful(left) != nil, !refused.contains(word.typed) else { break }
				let isAsTyped = word.good.isSame(as: word.typed)
				let good = words.correct(left, typed: word.typed, next: following, beyond: isAsTyped ? beyond : .open)
				if let good, !good.isSame(as: word.good) {
					better = Part(lead: Typist.lead(left, word.good), stood: word.good, typed: word.typed, good: good)
				}
			}
			if let better {
				mend.parts.insert(contentsOf: [better] + (kept.map { [$0] } ?? []), at: 0)
				(kept, after, mend.again) = (nil, better, i + 1)
			} else {
				guard kept == nil, after != nil, word.good.isSame(as: word.typed) else { break }
				kept = Part(lead: Typist.lead(left, word.good), stood: word.good, typed: word.typed, good: word.good)
				after = kept
			}
			beyond = following
		}
		return mend.parts.contains(where: \.isChanged) ? mend : nil
	}

	private func correct(_ line: String, _ key: String) -> Bool {
		guard Typist.ends.contains(key), key != "\n" || options.correctsBeforeEnter else { return false }
		let next: WordService.Following = Typist.closes.contains(key) ? .end : Typist.cuts.contains(key) ? .cut : .open
		var text = line
		var gap = ""
		var made: Mend?
		if let space = line.unicodeScalars.last.map(String.init), Typist.spaces.contains(space) {
			// A sign after a space, « j’ai manger ! »: the word was judged without knowing that its sentence ended.
			let most = key == "\n" ? line.unicodeScalars.count : 1
			let count = line.unicodeScalars.reversed().prefix(most).prefix { Typist.spaces.contains(String($0)) }.count
			(text, gap) = (String(line.unicodeScalars.dropLast(count)), String(String.UnicodeScalarView(line.unicodeScalars.suffix(count))))
			if !Typist.spaces.contains(key), correction(text) == .auto { made = again(Mend(), text, next) }
		} else {
			made = mend(line, next)
		}
		guard let mend = made else {
			if let word = words?.word(line), !word.isEmpty { end(Part(lead: "", stood: word, typed: word, good: word)) }
			return false
		}
		let from = mend.parts.map { $0.lead + $0.stood }.joined(separator: " ")
		let to = mend.parts.map { $0.lead + $0.good }.joined(separator: " ")
		put((from + gap).utf16.count, to + gap + key)
		// The words judged again take the place of what they were.
		ended.removeFirst(mend.again)
		for part in mend.parts {
			// Joined, its halves are no words any more, nor is what holds a sign: nothing judges them again.
			let isWord = Typist.isLettered(part.typed) && Typist.isLettered(part.good)
			end(isWord ? part : Part(lead: part.lead, stood: part.good, typed: part.good, good: part.good))
			if part.isChanged { mended[part.good] = part.typed }
		}
		learn(String(text.unicodeScalars.dropLast(from.unicodeScalars.count)) + to)
		last = Change(insert: to + gap + key, restore: from + gap + key, mend: mend.parts)
		corrected = mend.parts.last.flatMap { $0.isChanged ? ($0.typed, $0.good) : nil }
		words?.lift()
		return true
	}

	private func end(_ part: Part) { ended = Array(([part] + ended).prefix(Typist.again)) }

	/// Takes note of what the user gives back. A word changed by the next one stays right elsewhere: this field alone knows.
	private func refuse(_ parts: [Part]) {
		for (i, part) in parts.enumerated() where part.isChanged {
			// What holds a sign is no word to keep.
			if !Typist.isLettered(part.typed), !part.isJoined { refused.formUnion([part.typed, part.stood]) } else if part.isJoined { refuse(part.typed) } else if i == parts.count - 1 { refuse(part.stood) } else { refused.insert(part.typed) }
		}
	}

	private func learn(_ line: String, endedBy key: String) {
		guard options.learns, let end = key.unicodeScalars.first, !end.isLetterOrDigit, !Typist.joins.contains(end),
			line.unicodeScalars.last?.isLetter == true
		else { return }
		learn(line)
	}

	/// Keeps a word as it was typed, from now on.
	private func refuse(_ word: String) {
		refused.insert(word)
		if options.learns { word.contains(" ") ? words?.part(word) : words?.keep(word) }
	}

	// ======= Bar =======

	/// What to offer now, the best first: what the end of the word will write, what the star writes, the
	/// words, then the emojis and the hotstrings with letters left to type.
	public func tips() -> [Tip] {
		let taught = lesson.map { [Tip(label: Lessons.shown($0), kind: .lesson, removed: "")] } ?? []
		guard options.tips > 0, deadKey == nil else { return taught }
		let known = addressTips()
		// Inside an address no word is expected.
		if takesAddresses, isInAddress(token) { return known }
		guard options.takesWords else { return [] }
		if options.changesSelection, options.isProse, let text = target?.selected {
			let changes = Selection.changes(text, rules.selection)
			if !changes.isEmpty {
				return [Tip(label: "Hotstring", kind: .adds(text), removed: "")]
					+ changes.map { Tip(label: $0.label, kind: .changed($0.text), removed: "") }
			}
		}
		let line = line
		if let around = around(line) { return around }
		let others = otherDrawn(line)
		if !others.isEmpty { return others }
		let token = token
		var out = taught
		func offer(_ tips: [Tip], at place: Int? = nil) {
			let new = tips.filter { tip in !out.contains { $0.label.isSame(as: tip.label) } }
			out.insert(contentsOf: new, at: min(place ?? out.count, out.count))
		}
		if let sum = sum(line) { offer([sum]) }
		let taken = takenTip(line)
		if let taken { offer([taken]) }
		if let whole = whole(line) { offer([whole]) }
		let correction = correction(line)
		if correction != .off, let word = doubtful(line), let good = words?.correct(line), !good.isSame(as: word) {
			// Space writes the learned word, and corrects nothing then.
			let isSure = correction == .auto && taken?.taker != .space
			offer([Tip(label: good, kind: isSure ? .correction : .word, removed: word)])
			if isSure { offer([Tip(label: "« \(word) »", kind: .keep, removed: word)]) }
		}
		// The keyboard is drawn first, and draws its bar again once they are read.
		let hotstrings = (hotstrings.isRead ? hotstrings.suggest(token, max: options.tips) : []).compactMap { entry in
			Hotstrings.output(entry, begun: token).map { text in
				let left = String(entry.trigger.unicodeScalars.dropFirst(token.unicodeScalars.count))
				return Tip(label: text, kind: .hotstring(left: left), removed: token)
			}
		}
		let isStarred = { (tip: Tip) in tip.kind == .hotstring(left: Hotstrings.magic) }
		offer(hotstrings.filter(isStarred))
		let first = out.count
		if let words, options.guesses {
			let typed = words.word(line)
			let suggests = !typed.isEmpty || options.offersNext
			offer(!suggests ? [] : words.suggest(line, max: options.tips).map { Tip(label: $0, kind: .word, removed: typed) })
			// After a capital of the user's own, a name is what is meant.
			let isCapital = typed.first?.isUppercase == true && !words.startsSentence(line)
			offer(named(typed), at: isCapital ? first : min(out.count, first + Typist.ahead))
		}
		let behind = min(out.count, first + Typist.ahead)
		offer(hotstrings.filter { !isStarred($0) }, at: behind)
		// In a text, an address is the least likely of what these letters begin: one alone, behind the words.
		offer(Array(known.prefix(1)), at: behind)
		if let word = lastWord(line), let named = emojisNamed?(word, Typist.emojis) {
			offer(named.map { Tip(label: $0, kind: .emoji, removed: "") }, at: behind)
		}
		return out
	}

	/// The last two words as the one they make: « porte-monnaie », « something ».
	private func whole(_ line: String) -> Tip? {
		guard options.offersWhole, let words, let made = words.whole(line, isHyphened: rules.isHyphened) else { return nil }
		return Tip(label: made.word, kind: .word, removed: made.parts)
	}

	/// The result of the sum that ends the line, for the page of signs too, which offers no word.
	public func sum() -> Tip? { options.takesWords ? sum(line) : nil }

	private func sum(_ line: String) -> Tip? {
		guard options.sums, line.contains("=") else { return nil }
		return Sum.result(of: line, separator: options.decimalSeparator).map { Tip(label: $0, kind: .sum, removed: "") }
	}

	/// Whether the star would write a hotstring here, as far as they are read.
	public var isStarReady: Bool {
		guard options.takesWords, deadKey == nil, hotstrings.isRead else { return false }
		let line = line
		return !line.isEmpty && hotstrings.match(line, Hotstrings.magic) != nil
	}

	/// The last word of a text, whether it is finished or not.
	private func lastWord(_ line: String) -> String? {
		let scalars = line.unicodeScalars
		let end = scalars.lastIndex { !$0.isWhitespace }.map(scalars.index(after:)) ?? scalars.startIndex
		let word = scalars[..<end].reversed().prefix(while: \.isLetter).reversed()
		return word.isEmpty ? nil : String(String.UnicodeScalarView(word))
	}

	/// What the word around the cursor could be instead, or nil when the cursor stands after its end.
	private func around(_ line: String) -> [Tip]? {
		guard options.isProse, let words, let target else { return nil }
		let head = words.word(line)
		let text = target.after
		let after = String(String.UnicodeScalarView(text.unicodeScalars.prefix(while: \.isLetter)))
		let typed = mended[head + after]
		// At the end of a text the word is still being written.
		guard !head.isEmpty, !after.isEmpty || (typed != nil && !text.isEmpty) else { return nil }
		let kept = typed.map { [Tip(label: "« \($0) »", kind: .instead(after: after), removed: head)] } ?? []
		return kept + words.alternatives(line + after, max: Typist.alternatives * options.tips).filter { $0 != typed }.map {
			Tip(label: $0, kind: .instead(after: after), removed: head)
		}
	}

	/// Whether the bar offers to make a hotstring of what is selected.
	var offersHotstring: Bool { target?.selected != nil && tips().contains { if case .adds = $0.kind { true } else { false } } }

	/// What a long press on an offer may do.
	public enum Answer: Equatable, Sendable {
		/// The word is one of the user's own from now on.
		case learn(String)
		/// It is never offered again.
		case forget(String)
		/// A hotstring will write it.
		case hotstring(String)
		/// Nothing changes.
		case keep
	}

	/// What a long press on an offer asks, or nothing when it does nothing. A code serves once, and nothing private is
	/// written by an abbreviation.
	public func answers(_ tip: Tip) -> [Answer] {
		switch tip.kind {
		case .word: return learning(tip.label) + [.forget(tip.label), .hotstring(tip.label), .keep]
		case .address: return [.forget(tip.label), .hotstring(tip.label), .keep]
		case .copied(let text): return tip.isWhole || tip.isPrivate ? [] : [.hotstring(text), .keep]
		case .keep: return typed(tip.removed)
		case .instead(let after): return mended[tip.removed + after].map { tip.label == "« \($0) »" ? typed($0) : [] } ?? []
		default: return []
		}
	}

	private func typed(_ word: String) -> [Answer] { learning(word) + [.hotstring(word), .keep] }

	private func learning(_ word: String) -> [Answer] {
		guard options.learns, let words, words.takes(word), !words.knows(word), !names.has(word) else { return [] }
		return [.learn(word)]
	}

	/// Does what the user answered: a forgotten word leaves what was learned, and no correction writes it.
	public func answer(_ answer: Answer, _ tip: Tip) {
		switch answer {
		case .learn(let word): words?.keep(word)
		case .forget(let text): if tip.kind == .address { addresses?.forget(text) } else { words?.ban(text) }
		// The screen opens the form.
		case .hotstring, .keep: break
		}
	}

	/// Writes what the bar offered. A text the user copied is no typing, nor one that they saved or selected.
	public func take(_ tip: Tip) {
		switch tip.kind {
		case .copied, .saved, .changed, .lesson: write(tip)
		default: counted(isKey: false) { write(tip) }
		}
	}

	private func write(_ tip: Tip) {
		moved()
		switch tip.kind {
		case .keep: return refuse(tip.removed)
		case .lesson: return
		case .instead(let after):
			// What was typed is shown between quotes.
			let typed = mended[tip.removed + after].flatMap { tip.label == "« \($0) »" ? $0 : nil }
			if let typed { refuse(typed) }
			target?.move(after.count)
			return put((tip.removed + after).utf16.count, typed ?? tip.label)
		case .emoji:
			let isApart = line.unicodeScalars.last.map { !$0.isWhitespace } ?? false
			put(0, (isApart ? " " : "") + tip.label)
			return putOwnSpace()
		case .word, .correction:
			learn(String(line.unicodeScalars.dropLast(tip.removed.unicodeScalars.count)) + tip.label)
		case .sum: return put(0, tip.label)
		case .copied(let text): return put(0, text)
		case .saved(let text): return put(tip.removed.utf16.count, text)
		case .changed(let text):
			// An empty text would write nothing, and leave what is selected where it is.
			if text.isEmpty, target?.selected != nil { target?.deleteBackward() }
			put(0, text)
			// iOS selects nothing for a keyboard: Shift still finds the text before the cursor.
			recased = text
			return
		case .adds, .pad, .signals, .refuse: preconditionFailure("\(tip.kind) is no text")
		case .drawn: return put(tip.removed.utf16.count, tip.label)
		case .address:
			put(tip.removed.utf16.count, tip.label)
			address = tip.label
			return
		case .hotstring, .name: break
		}
		put(tip.removed.utf16.count, tip.label)
		if options.hasSpaceAfterTip { putOwnSpace() }
	}

	// ======= Drawn words =======

	/// What may stand right before a word without a space, besides a letter or a digit: a word drawn after it has one.
	private static let joined = Set(",;:!?.…)]»%".unicodeScalars)

	/// Whether a finger that slides over the keys may draw a word here.
	public var canDraw: Bool { options.isProse && options.takesWords && deadKey == nil && words?.draws == true }

	/// A word was drawn over the keys: it is written after a space, and Backspace takes it back whole.
	/// - Parameters:
	///   - trace: Where the finger went, in key widths.
	///   - keys: The middle of the key that writes each letter.
	///   - cased: Gives a word the capitals that Shift asked for.
	/// - Returns: Whether a word was recognized.
	func draw(_ trace: [SIMD2<Float>], keys: [String: SIMD2<Float>], cased: (String) -> String) throws -> Bool {
		guard canDraw, let words else { return false }
		moved()
		let line = line
		let isApart = target?.selected == nil
			&& (line.unicodeScalars.last.map { $0.isLetterOrDigit || Typist.joined.contains($0) } ?? false)
		if isApart { learn(line, endedBy: " ") }
		let found = try words.drawn(trace, keys: keys, after: isApart ? line + " " : line, names: names.texts).map(cased)
		guard let word = found.first else { return false }
		let text = (isApart ? " " : "") + word
		// The finger went down once, as for a key.
		counted { put(0, text) }
		if options.erasesDrawn { last = Change(insert: text, restore: "", mend: nil) }
		drawn = (word, Array(found.dropFirst()))
		return true
	}

	/// What else the word just drawn could be, first in the bar until the text goes on.
	private func otherDrawn(_ line: String) -> [Tip] {
		guard let (word, others) = drawn, line.hasSuffix(word), target?.after.allSatisfy(\.isWhitespace) == true else { return [] }
		return others.prefix(Typist.alternatives * options.tips).map { Tip(label: $0, kind: .drawn, removed: word) }
	}

	/// The letters expected next, each with its share.
	public func nextLetters() -> [String: Float] {
		options.takesWords && options.guesses && deadKey == nil ? words?.nextLetters(line) ?? [:] : [:]
	}
}
