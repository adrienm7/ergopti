// apps/ergoptia/src/ios/src/core/Hotstrings.swift

import Foundation

/// The hotstring rules of the Ergopti engine (matcher.ts of the browser
/// package), without the overlap rule, as the Android keyboard has them.
public final class Hotstrings {
	/// How an abbreviation is recognized.
	public struct Flags: OptionSet, Sendable {
		public let rawValue: Int

		public init(rawValue: Int) { self.rawValue = rawValue }

		/// Only at the start of a word.
		public static let wordStart = Flags(rawValue: 1)
		/// At its last character, without waiting for what ends the word.
		public static let immediate = Flags(rawValue: 2)
		/// The output is written as it is, whatever the case typed.
		public static let fixedOutput = Flags(rawValue: 4)
		/// Only in the case of the trigger.
		public static let sameCase = Flags(rawValue: 8)
		/// Nothing that is typed next may begin inside what it writes.
		public static let final = Flags(rawValue: 16)
	}

	public struct Entry: Sendable {
		public let trigger: String
		public let output: String
		public let flags: Flags
		let priority: Int
		let lower: String
		let rank: Int
	}

	/// What replaces the text before the cursor.
	public struct Edit: Equatable, Sendable {
		/// The UTF-16 units to remove before the cursor.
		public let remove: Int
		public let insert: String
		/// What Backspace gives back just after.
		public let restore: String
	}

	private struct Hit {
		let entry: Entry
		let output: String
		let typed: String
	}

	public static let magic = "★"
	/// Above every shipped one: what the user wrote wins.
	public static let ownPriority = Tuning.Hotstrings.ownPriority
	private static let ends = Set(" \t\n\r★,;.!?:".unicodeScalars.map(String.init))
	/// What the French Shift level types for a sign, with either no-break space (utils_core.lua UPPER_TRIGGERS).
	private static let shifted: [Unicode.Scalar: [String]] = [
		"'": ["\u{202F}?", "\u{00A0}?"],
		",": ["\u{202F}:", "\u{202F};", "\u{00A0}:", "\u{00A0};"],
		".": ["\u{202F}:", "\u{00A0}:"],
	]
	/// Beyond this many signs, those of a trigger are taken as they are only (utils_core.lua trig_upper).
	private static let mostShiftedSigns = Tuning.Hotstrings.maxShiftedSigns
	private static let quotes = Set("“”«\u{00A0}\u{202F}‘’‚„‹「『»›".unicodeScalars)
	/// What the files put between two lines, and between two fields. They are read as bytes: the keyboard reads thousands of
	/// lines each time it opens, and characters cost several times more.
	private static let (newLine, tab) = (UInt8(ascii: "\n"), UInt8(ascii: "\t"))
	/// The fewest letters that call for suggestions.
	private static let shortest = Tuning.Hotstrings.shortest

	private var immediate: [String: [Int]] = [:]
	private var ending: [String: [Int]] = [:]
	/// The final entries that wait for the end of the word, once more: they may hold back one that does not wait.
	private var finals: [String: [Int]] = [:]
	private var entries: [Entry] = []
	/// Each entry as a search compares it, written at the first one: its next letters read them again.
	private var folded: [String] = []
	/// The capital forms whose signs are shifted: matched, never suggested.
	private var forms: [Entry] = []
	private var longest = 0
	/// The most hotstrings one key writes, each found in the text of the one before; one lets none follow.
	public var links = 1
	/// What adds them all, until it is done.
	private var unread: ((Hotstrings) -> Void)?

	public init() {}

	/// - Parameter fill: Adds them all, when `read()` asks it or at the first key: the keyboard is drawn before.
	public init(later fill: @escaping (Hotstrings) -> Void) { unread = fill }

	public var isRead: Bool { unread == nil }

	public func read() {
		guard let fill = unread else { return }
		unread = nil
		fill(self)
	}

	public var count: Int {
		read()
		return entries.count
	}
	/// The most lines a search shows.
	public static let mostFound = Tuning.Lessons.found

	/// The active ones whose abbreviation or text holds what is asked, whatever its capitals and accents.
	public func find(_ asked: String) -> [Entry] {
		read()
		let asked = Emojis.fold(asked.split(whereSeparator: \.isWhitespace).joined(separator: " "))
		for entry in entries.dropFirst(folded.count) { folded.append(Emojis.fold(entry.trigger + "\t" + entry.output)) }
		return asked.isEmpty ? entries : zip(entries, folded).filter { $1.contains(asked) }.map(\.0)
	}

	/// Every active one, the first added first.
	public var all: [Entry] {
		read()
		return entries
	}

	/// Adds the lines « trigger TAB output TAB flags TAB priority » of a family.
	public func add(lines: String) throws {
		for line in lines.utf8.split(separator: Hotstrings.newLine) {
			let fields = line.split(separator: Hotstrings.tab, omittingEmptySubsequences: false).map { Hotstrings.unescape(Substring($0)) }
			guard fields.count == 4, let flags = Int(fields[2]), let priority = Int(fields[3]) else {
				throw KeyboardDataError("hotstrings: malformed line « \(Substring(line)) »")
			}
			add(fields[0], fields[1], Flags(rawValue: flags), priority: priority)
		}
	}

	/// The families of a file that came with a language, each as `add(lines:)` reads it: a line there starts with its family.
	public static func families(_ file: String) throws -> [String: String] {
		var file = file
		// As bytes, a line at a time: as texts, cutting the file took a sixth of the time to read the hotstrings.
		return try file.withUTF8 { bytes in
			var families: [String: [UInt8]] = [:]
			var (name, lines) = (bytes[..<0], [UInt8]())
			func close() { if !name.isEmpty { families[String(decoding: name, as: UTF8.self), default: []] += lines } }
			for line in bytes.split(separator: newLine) {
				guard let tab = line.firstIndex(of: tab), tab > line.startIndex else {
					throw KeyboardDataError("hotstrings: no family in « \(String(decoding: line, as: UTF8.self)) »")
				}
				// Its lines follow each other: a family is copied at once.
				if !line[..<tab].elementsEqual(name) {
					close()
					(name, lines) = (line[..<tab], [])
				}
				lines.append(contentsOf: line[(tab + 1)...])
				lines.append(newLine)
			}
			close()
			return families.mapValues { String(decoding: $0, as: UTF8.self) }
		}
	}

	static func unescape(_ field: Substring) -> String {
		// Few have one, and looking for it among bytes costs far less than among characters.
		guard field.utf8.contains(UInt8(ascii: "\\")) else { return String(field) }
		return String(field.replacing("\\n", with: "\n").replacing("\\t", with: "\t"))
	}

	public func add(_ trigger: String, _ output: String, _ flags: Flags, priority: Int) {
		let entry = Entry(
			trigger: trigger, output: output, flags: flags, priority: priority, lower: Casing.lower(trigger),
			rank: entries.count
		)
		place(entry, at: entry.rank)
		entries.append(entry)
		if flags.isDisjoint(with: [.fixedOutput, .sameCase]) { addShifted(entry) }
	}

	/// The capital forms of a trigger with a sign shifted; `output` answers for the signs all typed as they are.
	private func addShifted(_ entry: Entry) {
		let scalars = Array(entry.lower.unicodeScalars)
		let signs = scalars.filter { Hotstrings.shifted[$0] != nil }.count
		guard let first = scalars.first, signs > 0 else { return }
		let rest = String(entry.lower.unicodeScalars.dropFirst())
		// The Title form of a same text is placed first, so it wins.
		for sign in Hotstrings.shifted[first] ?? [] { addForm(of: entry, sign + rest, Casing.title(entry.output)) }
		guard signs <= Hotstrings.mostShiftedSigns else { return }
		var uppers = [""]
		for scalar in scalars {
			let typed = (Hotstrings.shifted[scalar] ?? []) + [Casing.upper(String(scalar))]
			uppers = uppers.flatMap { beginning in typed.map { beginning + $0 } }
		}
		// The last form has every sign as it is.
		for upper in uppers.dropLast() { addForm(of: entry, upper, Casing.upper(entry.output)) }
	}

	private func addForm(of entry: Entry, _ trigger: String, _ output: String) {
		let form = Entry(
			trigger: trigger, output: output, flags: entry.flags.union(.sameCase), priority: entry.priority,
			lower: Casing.lower(trigger), rank: entry.rank
		)
		place(form, at: ~forms.count)
		forms.append(form)
	}

	/// The entry a table names: a form has the complement of its place.
	private func entry(at place: Int) -> Entry { place < 0 ? forms[~place] : entries[place] }

	private func place(_ added: Entry, at place: Int) {
		let key = Hotstrings.key(added.lower)
		func insert(in table: inout [String: [Int]]) {
			let same = table[key] ?? []
			// The highest priority first, then the oldest.
			table[key, default: []].insert(place, at: same.firstIndex { entry(at: $0).priority < added.priority } ?? same.count)
		}
		if added.flags.contains(.immediate) {
			insert(in: &immediate)
		} else {
			insert(in: &ending)
			if added.flags.contains(.final) { insert(in: &finals) }
		}
		longest = max(longest, added.trigger.utf16.count)
	}

	/// Both small sigmas are the same letter.
	private static func key(_ lower: String) -> String {
		lower.unicodeScalars.contains("ς") ? lower.replacing("ς", with: "σ") : lower
	}

	private static func isInWord(_ c: Unicode.Scalar) -> Bool {
		if quotes.contains(c) { return false }
		return c.value > 127 || c == "@" || c == "_" || ("0"..."9").contains(c) || ("a"..."z").contains(c)
			|| ("A"..."Z").contains(c)
	}

	/// The entry that the end of a text completes, among those of a priority above `floor`.
	private func best(_ text: String, in table: [String: [Int]], over floor: Int = .min) -> Hit? {
		let scalars = text.unicodeScalars
		// From the longest end of the text to the shortest.
		var at = scalars.endIndex
		var starts: [String.Index] = []
		var length = 0
		while at > scalars.startIndex {
			at = scalars.index(before: at)
			length += UTF16.width(scalars[at])
			if length > longest { break }
			starts.append(at)
		}
		for at in starts.reversed() {
			let typed = String(scalars[at...])
			guard let candidates = table[Hotstrings.key(Casing.lower(typed))] else { continue }
			let before = at > scalars.startIndex ? scalars[scalars.index(before: at)] : nil
			for entry in candidates.map({ entry(at: $0) }) where entry.priority > floor {
				if entry.flags.contains(.wordStart), let before, Hotstrings.isInWord(before) { continue }
				if let output = Hotstrings.output(entry, whole: typed) {
					return Hit(entry: entry, output: output, typed: typed)
				}
			}
		}
		return nil
	}

	/// The output of a trigger typed whole, in the case it was typed in, or nil when that case is not one of its own.
	private static func output(_ entry: Entry, whole typed: String) -> String? {
		if entry.flags.contains(.sameCase) { return typed.isSame(as: entry.trigger) ? entry.output : nil }
		if entry.flags.contains(.fixedOutput) || typed.isSame(as: entry.lower) { return entry.output }
		if typed.isSame(as: Casing.title(entry.lower)) { return Casing.title(entry.output) }
		return typed.isSame(as: Casing.upper(entry.lower)) ? Casing.upper(entry.output) : nil
	}

	/// The output in the case the beginning of the trigger announces; nil when typing the rest would replace nothing.
	public static func output(_ entry: Entry, begun typed: String) -> String? {
		if entry.flags.contains(.fixedOutput) { return entry.output }
		if entry.flags.contains(.sameCase) { return entry.trigger.hasPrefix(typed) ? entry.output : nil }
		let lower = Casing.lower(typed)
		if typed.isSame(as: lower) { return entry.output }
		if typed.isSame(as: Casing.title(lower)) { return Casing.title(entry.output) }
		return typed.isSame(as: Casing.upper(lower)) ? Casing.upper(entry.output) : nil
	}

	private static func bare(_ typed: String) -> String {
		typed.hasSuffix(magic) ? String(typed.dropLast()) : typed
	}

	/// What an entry does once it is found.
	private enum Found {
		case edit(Edit, isFinal: Bool)
		/// It changes nothing, and no other takes its place.
		case mask(isFinal: Bool)
	}

	/// The end of the text that a final entry wrote: nothing begins inside it.
	private var sealed: String?
	/// The text whose last word is that of a final entry that changes nothing: the next key ends no other there.
	private var claimed: String?

	/// What typing `key` after `before` would replace, or nil when the key would be typed as it is.
	public func match(_ before: String, _ key: String) -> Edit? {
		guard case .edit(let edit, _) = decide(before, key) else { return nil }
		return edit
	}

	/// As match, for a key that is typed: what a final entry wrote is no part of the next abbreviation.
	func press(_ before: String, _ key: String) -> Edit? {
		if open(before) == before.startIndex { sealed = nil }
		let found = decide(before, key)
		claimed = nil
		switch found {
		case .edit(let edit, let isFinal):
			if isFinal {
				let text = String(decoding: before.utf16.dropLast(edit.remove), as: UTF16.self) + edit.insert
				sealed = String(text.suffix(Tuning.Hotstrings.sealed))
			}
			return edit
		case .mask(true): claimed = before + key
		default: break
		}
		return nil
	}

	/// Where what the next key may complete begins.
	private func open(_ before: String) -> String.Index {
		sealed.flatMap { before.range(of: $0, options: .literal)?.upperBound } ?? before.startIndex
	}

	/// Whether a final entry that waits for the end of the word is worth more than this one, which does not wait.
	private func holds(_ text: String, _ now: Hit) -> Bool {
		guard !finals.isEmpty, let hit = best(text, in: finals, over: now.entry.priority) else { return false }
		return hit.typed.utf16.count >= now.typed.utf16.count
	}

	/// The entry a text completes without waiting for the end of the word; nil when a final one that waits is worth more.
	private func immediate(_ text: String) -> Hit? {
		best(text, in: immediate).flatMap { holds(text, $0) ? nil : $0 }
	}

	private func decide(_ whole: String, _ key: String) -> Found? {
		read()
		let before = String(whole[open(whole)...])
		let now = immediate(before + key)
		var ended: Hit?
		var space = ""
		if Hotstrings.ends.contains(key), claimed.map({ !$0.isSame(as: whole) }) ?? true {
			var body = before
			// French typography puts a space before a colon: it goes with the sign.
			if key == ":" || key == ";", let last = before.unicodeScalars.last, last.isNoBreak {
				space = String(last)
				body = String(before.unicodeScalars.dropLast())
			}
			ended = best(body, in: ending)
		}
		if let ended, now.map({ Hotstrings.wins(ended, over: $0) }) ?? true {
			if ended.output.isSame(as: ended.typed) { return .mask(isFinal: false) }
			let echo = key == Hotstrings.magic ? "" : space + key
			let edit = Edit(
				remove: ended.typed.utf16.count + space.utf16.count, insert: ended.output + echo,
				restore: Hotstrings.bare(ended.typed) + echo
			)
			return chained(before, edit, ended, echo: echo, end: space + key)
		}
		guard let now else { return nil }
		if now.output.isSame(as: now.typed) { return .mask(isFinal: now.entry.flags.contains(.final)) }
		let edit = Edit(
			remove: now.typed.utf16.count - key.utf16.count, insert: now.output, restore: Hotstrings.bare(now.typed)
		)
		return chained(before, edit, now, echo: "", end: "")
	}

	/// The one edit of a first hotstring and of those its text triggers in turn, none twice nor after a final one
	/// (cascade.lua of the computers).
	/// - Parameters:
	///   - echo: What the key writes after them all.
	///   - end: What ended the first word and ends the next ones too; empty after an immediate hotstring. One that would
	///     swallow it ends the chain.
	private func chained(_ before: String, _ edit: Edit, _ first: Hit, echo: String, end: String) -> Found {
		let kept = before.utf16.count - edit.remove
		var start = kept
		var text = String(decoding: before.utf16.prefix(kept), as: UTF16.self) + first.output
		var used: Set<Int> = [first.entry.rank]
		var isFinal = first.entry.flags.contains(.final)
		while used.count < links, !isFinal {
			let now = immediate(text + end)
			guard let next = end.isEmpty ? now : best(text, in: ending), !next.output.isSame(as: next.typed),
				end.isEmpty || now.map({ Hotstrings.wins(next, over: $0) }) ?? true, used.insert(next.entry.rank).inserted
			else { break }
			let left = text.utf16.count - next.typed.utf16.count
			start = min(start, left)
			text = String(decoding: text.utf16.prefix(left), as: UTF16.self) + next.output
			isFinal = next.entry.flags.contains(.final)
		}
		if used.count == 1 { return .edit(edit, isFinal: isFinal) }
		let whole = Edit(
			remove: before.utf16.count - start, insert: String(decoding: text.utf16.dropFirst(start), as: UTF16.self) + echo,
			restore: String(decoding: before.utf16.prefix(kept).dropFirst(start), as: UTF16.self) + edit.restore
		)
		return .edit(whole, isFinal: isFinal)
	}

	private static func wins(_ a: Hit, over b: Hit) -> Bool {
		let (long, other) = (a.typed.utf16.count, b.typed.utf16.count)
		return long > other || (long == other && a.entry.priority > b.entry.priority)
	}

	/// The entries whose trigger begins with the word being typed, the most useful first.
	public func suggest(_ word: String, max: Int) -> [Entry] {
		guard word.utf16.count >= Hotstrings.shortest, max > 0 else { return [] }
		read()
		let start = Casing.lower(word)
		let found = entries.filter {
			$0.lower.hasPrefix(start) && Hotstrings.output($0, begun: word) != nil && !$0.output.contains("\n")
				&& !$0.output.isSame(as: $0.trigger)
		}.sorted {
			if $0.priority != $1.priority { return $0.priority > $1.priority }
			let (a, b) = ($0.trigger.utf16.count, $1.trigger.utf16.count)
			return a != b ? a < b : $0.rank < $1.rank
		}
		var seen = Set<String>()
		return Array(found.filter { seen.insert($0.output).inserted }.prefix(max))
	}
}

extension String {
	/// Whether two texts are the same characters: « é » in one sign and in two are not, unlike with ==.
	func isSame(as other: String) -> Bool { utf8.elementsEqual(other.utf8) }
}
