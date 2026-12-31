// apps/ergoptia/src/ios/src/core/PhraseWatch.swift

import Foundation

/// Tells the phrases typed often what the keys write, and what the bar offers for the one proposed.
public final class PhraseWatch {
	/// Whether this field is counted: never one of code, of an address, nor one of ours.
	var listens = false
	/// Whether iOS says that this field holds a password.
	public var isSecret = false
	private let rules: Phrases
	private var book: PhraseBook
	private let day: () -> Int
	/// A phrase that cannot be kept is lost, and typing goes on.
	private let failed: (Error) -> Void
	/// What the hotstrings of the user write.
	public var written: [String]
	/// What the keys left in the field, for an application that sends it with a button of its own.
	private var line = ""

	public init(
		_ rules: Phrases, _ book: PhraseBook, written: [String], day: @escaping () -> Int = PhraseWatch.today,
		failed: @escaping (Error) -> Void
	) {
		(self.rules, self.book, self.written, self.day, self.failed) = (rules, book, written, day, failed)
	}

	/// The days since 1970.
	public static func today() -> Int { Notices.calendar.dateComponents([.day], from: Date(timeIntervalSince1970: 0), to: Date()).day! }

	public var proposed: String? { book.proposed }

	private var isOn: Bool { listens && !isSecret }

	/// Another field: what the one before held is no line of this one.
	func leave() { line = "" }

	/// A key wrote this.
	/// - Parameters:
	///   - line: What stood before it.
	///   - text: What stands before the cursor now. After a new line the application may show none of it.
	func struck(_ key: String, over line: String, now text: String) {
		guard isOn else { return }
		book.strike(key)
		self.line = text
		if key == "\n" {
			end(text.hasSuffix(key) ? text : line + key)
			self.line = ""
		} else if rules.isEnd(key: key), text.hasSuffix(key) { end(text) } else if key == " ", text.hasSuffix(". "), line.hasSuffix(" ") {
			// Two spaces wrote a period.
			end(String(text.dropLast()))
		}
	}

	/// The application changed the field: an empty one was sent.
	public func fieldChanged(isEmpty: Bool) {
		guard isOn, isEmpty, !line.isEmpty else { return }
		end(line + "\n")
		line = ""
	}

	private func end(_ text: String) {
		do { _ = try book.end(text, written: written, day: day()) } catch { failed(error) }
	}

	/// The user made a hotstring of it, or wants none.
	public func answer() { do { try book.answer(day: day()) } catch { failed(error) } }

	// ======= Bar =======

	/// The proposal: one touch takes it, one refuses it, one ends them all.
	public var tips: [Tip] {
		guard let phrase = book.proposed else { return [] }
		func tip(_ label: String, _ step: Tip.PhraseStep) -> Tip { Tip(label: label, kind: .phrase(step), removed: "") }
		return [
			tip(Texts.Phrases.offer.with("phrase", Self.short(phrase)), .make), tip(Texts.Phrases.refuse, .refuse), tip(Texts.Phrases.never, .never)
		]
	}

	/// What the bar shows while the abbreviation is typed: the way out, then what it will write.
	public static func tips(naming phrase: String, _ typed: String) -> [Tip] {
		let label = trigger(typed).map { Texts.Phrases.named.with("trigger", $0).with("phrase", short(phrase)) }
			?? (typed.isBlank ? Texts.Phrases.name : Texts.Phrases.unnamed)
		return [
			Tip(label: Texts.Phrases.cancel, kind: .phrase(.cancel), removed: ""), Tip(label: label, kind: .phrase(.keep), removed: "")
		]
	}

	/// The abbreviation typed, which the star ends; nil when it is none. The file of the hotstrings cuts a line at its « = ».
	public static func trigger(_ typed: String) -> String? {
		let name = typed.trimmingCharacters(in: .whitespaces)
		return name.isEmpty || name.contains(" = ") ? nil : name + Hotstrings.magic
	}

	private static func short(_ phrase: String) -> String {
		let line = phrase.split(whereSeparator: \.isWhitespace).joined(separator: " ")
		return line.count > Tuning.Lessons.shown ? line.prefix(Tuning.Lessons.shown).trimmingCharacters(in: .whitespaces) + "…" : line
	}
}

private extension String {
	var isBlank: Bool { allSatisfy(\.isWhitespace) }
}
