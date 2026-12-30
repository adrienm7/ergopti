// apps/ergoptia/src/ios/src/core/Capitals.swift

import Foundation

/// The capitals nobody asked for, and those the end of a sentence alone does not tell (Capitals.java).
public struct Capitals: Sendable {
	/// What a dot shortens, in lower case and without its last dot.
	private let shortened: [String]
	/// Those of them that stand before a name, which has its capital although no sentence starts.
	private let titles: Set<String>
	/// Where the user wrote a small letter although the keyboard had raised it, or nil.
	private var refused: String?
	/// Where the keyboard last raised the next letter, or nil.
	private var raised: String?

	public init(shortened: [String], titles: [String]) { (self.shortened, self.titles) = (shortened, Set(titles)) }

	/// Another field: what was refused there says nothing here.
	mutating func forget() { (refused, raised) = (nil, nil) }

	/// Whether the next letter is a capital.
	/// - Parameters:
	///   - line: The line before the cursor.
	///   - isStart: Whether the end of a sentence, or nothing, stands before.
	mutating func opens(_ line: String, isStart: Bool) -> Bool {
		let isUp = line != refused && (isStart ? !isMidway(line) : isQuoted(line))
		raised = isUp ? line : nil
		return isUp
	}

	/// A letter was typed: a small one where the keyboard had raised it stays small there.
	mutating func typed(_ letter: Unicode.Scalar, after line: String) {
		guard line == raised, letter.isLetter else { return }
		refused = String(letter) == Casing.lower(String(letter)) ? line : nil
		raised = nil
	}

	/// Whether the dot before is not the end of a sentence: « etc. », « p. ex. », or dots that leave it open.
	func isMidway(_ line: String) -> Bool {
		let text = Capitals.trimmed(line)
		if text.hasSuffix("…") || text.hasSuffix("...") { return true }
		guard text.hasSuffix(".") else { return false }
		let body = Casing.lower(String(text.dropLast()))
		return !titles.contains { Capitals.ends(body, with: $0) } && shortened.contains { Capitals.ends(body, with: $0) }
	}

	/// Whether a text ends with this, as a word of its own.
	private static func ends(_ body: String, with word: String) -> Bool {
		guard body.hasSuffix(word) else { return false }
		return body.dropLast(word.count).unicodeScalars.last.map { !$0.isLetterOrDigit } ?? true
	}

	/// Whether a quote has just been opened at the start of a sentence.
	private func isQuoted(_ line: String) -> Bool {
		let text = Capitals.trimmed(line)
		guard text.hasSuffix("«") else { return false }
		let rest = String(text.dropLast())
		let left = Capitals.trimmed(rest)
		guard let last = left.last else { return true }
		return left.count < rest.count && ".!?:".contains(last) && !isMidway(left)
	}

	private static func trimmed(_ text: String) -> String {
		var scalars = text.unicodeScalars
		while let last = scalars.last, last.isWhitespace || last.isNoBreak { scalars.removeLast() }
		return String(scalars)
	}
}
