// apps/ergoptia/src/ios/src/core/SignSpaces.swift

import Foundation

/// The no-break spaces of French, beside its signs and inside its quotes: that of a space typed there, or one more. The
/// next character confirms it or shows that the sign was code, an address or a smiley. The rules are those of the
/// computers (typography/rules.lua), and typography_vectors.json holds them together. It only answers what to write.
struct SignSpaces {
	/// What takes the place of the end of the text.
	struct Edit: Equatable {
		let erase: String
		let insert: String
	}

	/// A sign whose space the next character may take back.
	private struct Held {
		let sign: Unicode.Scalar
		/// The end it wrote, and what was typed there.
		var written: String
		var typed: String
	}

	/// Where an edit was made: the text before it, and what was typed there.
	private struct Place {
		let before: String
		let typed: String
		/// Whether that is all the text there was.
		let isWhole: Bool
	}

	private typealias Data = Tuning.Typography
	private static let quotes = Array(Data.quotes.unicodeScalars)
	private static let noBreak = Set(Data.noBreak.unicodeScalars)
	private static let blanks = noBreak.union(" \t\n\r".unicodeScalars)
	private static let spaces = table(Data.signSpaces)
	private static let followers = table(Data.afterSign)
	private static let schemes = Set(Data.urlSchemes)
	private static let (spaced, glued) = (Set(Data.beforeSpacedSign.unicodeScalars), Set(Data.beforeGluedSign.unicodeScalars))
	private static let codeSigns = Set(Data.wordChars.unicodeScalars)
	private static let fence = "```"

	private var held: Held?
	private var last: Place?
	/// The edit given back.
	private var kept: Place?

	/// Each character of a list with the rest of its text.
	private static func table(_ list: [String]) -> [Unicode.Scalar: String] {
		Dictionary(uniqueKeysWithValues: list.map { ($0.unicodeScalars.first!, String($0.unicodeScalars.dropFirst())) })
	}

	/// The cursor went elsewhere: nothing here is known any more.
	mutating func forget() { self = SignSpaces() }

	/// A character was erased.
	mutating func erased() { (held, last) = (nil, nil) }

	/// The last edit was undone, which gave this text back: its place is left alone.
	mutating func undone(_ text: String) {
		if let last, text.hasSuffix(last.typed) { kept = SignSpaces.place(String(text.unicodeScalars.dropLast(last.typed.unicodeScalars.count)), last.typed) }
		erased()
	}

	private static func place(_ text: String, _ typed: String) -> Place {
		let before = text.unicodeScalars.suffix(Data.placeMost)
		return Place(before: String(before), typed: typed, isWhole: before.count < Data.placeMost)
	}

	/// Before a key writes: what was typed, when the key shows that the sign before it was no punctuation; or nil.
	mutating func settles(_ before: String, _ key: Unicode.Scalar) -> Edit? {
		let written = held
		erased()
		guard var sign = written else { return nil }
		guard before.hasSuffix(sign.written), !SignSpaces.blanks.contains(key) else { return nil }
		guard SignSpaces.followers[sign.sign]?.unicodeScalars.contains(key) == true else {
			return Edit(erase: sign.written, insert: sign.typed)
		}
		// « ?! », « ?) »: still a sentence, and still to confirm.
		sign.written += String(key)
		sign.typed += String(key)
		held = sign
		return nil
	}

	/// Once a key wrote its character: what the end of the text becomes, or nil.
	/// - Parameters:
	///   - text: The text, with that character.
	///   - spacing: How the language of the text parts its signs from the words.
	mutating func after(_ text: String, _ spacing: AutomaticSpace.Spacing) -> Edit? {
		let typed = Array(text.unicodeScalars)
		guard spacing != .none, let key = typed.last, let edit = SignSpaces.edit(typed.dropLast(), key, spacing) else { return nil }
		let left = String(text.unicodeScalars.dropLast(edit.erase.unicodeScalars.count))
		if SignSpaces.isCode(String(text.unicodeScalars.dropLast())) || isKept(text, left) { return nil }
		last = SignSpaces.place(left, edit.erase)
		if SignSpaces.spaces[key] != nil { held = Held(sign: key, written: edit.insert, typed: edit.erase) }
		return edit
	}

	/// Whether this edit would touch the place where one was given back.
	private func isKept(_ text: String, _ left: String) -> Bool {
		guard let kept, let place = text.range(of: kept.before + kept.typed, options: [.literal, .backwards]),
			!kept.isWhole || place.lowerBound == text.startIndex
		else { return false }
		return left.utf16.count < text.utf16.distance(from: text.startIndex, to: place.upperBound)
	}

	// ======= The rule of each character =======

	private static func edit(_ before: ArraySlice<Unicode.Scalar>, _ key: Unicode.Scalar, _ spacing: AutomaticSpace.Spacing) -> Edit? {
		if key == " " || noBreak.contains(key) { return space(before, key, spacing) }
		if key == quotes[0] { return Edit(erase: String(key), insert: String(key) + Data.quoteSpace) }
		guard AutomaticSpace.isParted(key, spacing) else { return nil }
		return key == quotes[1] ? closes(before, key) : spaces[key].flatMap { sign(before, key, $0 + String(key)) }
	}

	/// A space after « is there already; one after a sign shows that it ended a word.
	private static func space(_ before: ArraySlice<Unicode.Scalar>, _ key: Unicode.Scalar, _ spacing: AutomaticSpace.Spacing) -> Edit? {
		guard let previous = before.last else { return nil }
		if noBreak.contains(previous) {
			return before.dropLast().last == quotes[0] ? Edit(erase: String(previous) + String(key), insert: String(previous)) : nil
		}
		guard key == " ", AutomaticSpace.isParted(previous, spacing), let space = spaces[previous], isGlued(before.dropLast(), previous)
		else { return nil }
		return Edit(erase: "\(previous) ", insert: "\(space)\(previous) ")
	}

	private static func closes(_ before: ArraySlice<Unicode.Scalar>, _ key: Unicode.Scalar) -> Edit? {
		guard let previous = before.last else { return nil }
		let insert = Data.quoteSpace + String(key)
		if previous == " " { return Edit(erase: " \(key)", insert: insert) }
		return blanks.contains(previous) ? nil : Edit(erase: String(key), insert: insert)
	}

	/// - Parameter insert: The sign with its space.
	private static func sign(_ before: ArraySlice<Unicode.Scalar>, _ key: Unicode.Scalar, _ insert: String) -> Edit? {
		if before.last == " " { return isProse(before.dropLast(), spaced) ? Edit(erase: " \(key)", insert: insert) : nil }
		// « 12:30 »: a number takes its space only once another one follows the colon.
		let digits = "0"..."9" as ClosedRange<Unicode.Scalar>
		let isNumber = key == ":" && word(before).allSatisfy(digits.contains)
		return isNumber || !isGlued(before, key) ? nil : Edit(erase: String(key), insert: insert)
	}

	/// Whether a text ends with a letter, a digit or one of these signs.
	private static func isProse(_ text: ArraySlice<Unicode.Scalar>, _ signs: Set<Unicode.Scalar>) -> Bool {
		text.last.map { $0.isLetterOrDigit || signs.contains($0) } ?? false
	}

	/// Whether a sign typed right after this text is the punctuation of its last word.
	private static func isGlued(_ text: ArraySlice<Unicode.Scalar>, _ key: Unicode.Scalar) -> Bool {
		let word = word(text)
		if !isProse(text, glued) || isCodeWord(word) { return false }
		// A drive letter, the name of an emoji, the beginning of an address.
		let isLetter = word.count == 1 && word.allSatisfy(\.isLetter)
		return key != ":" || !(isLetter || word.contains(":") || schemes.contains(Casing.lower(word.map(String.init).joined())))
	}

	private static func word(_ text: ArraySlice<Unicode.Scalar>) -> [Unicode.Scalar] {
		text.reversed().prefix { !blanks.contains($0) }.reversed()
	}

	// ======= Code =======

	/// Whether the character there may end a name.
	private static func isName(_ text: [Unicode.Scalar], at place: Int) -> Bool {
		text.indices.contains(place) && (text[place].isLetterOrDigit || text[place] == "_")
	}

	/// Whether a word is a path, an address, a file or a name of a program.
	private static func isCodeWord(_ word: [Unicode.Scalar]) -> Bool {
		word.indices.contains { i in
			codeSigns.contains(word[i]) || (word[i] == "(" && isName(word, at: i - 1))
				|| (word[i] == "." && isName(word, at: i - 1) && isName(word, at: i + 1))
		}
	}

	/// Whether the end of a text is code: between braces, in a fence, or in a line that has a mark of code or a call.
	private static func isCode(_ text: String) -> Bool {
		var braces = 0
		var previous: Unicode.Scalar = " "
		for scalar in text.unicodeScalars {
			// The brace of a smiley opens nothing.
			let isSmiley = previous == ":" || previous == ";"
			if scalar == "{", !isSmiley { braces += 1 }
			if scalar == "}", !isSmiley { braces = max(0, braces - 1) }
			previous = scalar
		}
		let line = String(String.UnicodeScalarView(text.unicodeScalars.reversed().prefix { $0 != "\n" }.reversed()))
		return braces > 0 || text.components(separatedBy: fence).count.isMultiple(of: 2)
			|| line.drop { $0 == " " || $0 == "\t" }.hasPrefix("=") || Data.lineMarkers.contains { line.contains($0) }
			|| isCalled(Array(line.unicodeScalars))
	}

	/// Whether a line ends inside the parentheses of a call.
	private static func isCalled(_ line: [Unicode.Scalar]) -> Bool {
		var open: [Bool] = []
		for i in line.indices {
			if line[i] == "(" { open.append(isName(line, at: i - 1)) }
			if line[i] == ")" { _ = open.popLast() }
		}
		return open.contains(true)
	}
}
