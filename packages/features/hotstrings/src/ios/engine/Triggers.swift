// packages/features/hotstrings/src/ios/engine/Triggers.swift

import Foundation

/// What an abbreviation meets among the hotstrings of the user, and the ones proposed for a text: the port of
/// hotstring_trigger_conflicts.js, which the editor of the computers runs. Both phones and it replay
/// trigger_advice.cases.json.
public struct Triggers: Sendable {
	/// These open a word without being a space or a sign of ASCII (utils_core.lua HOTSTRING_QUOTE_WORD_BOUNDARIES).
	private static let opening = Set("“”«\u{00A0}\u{202F}‘’‚„‹「『»›".unicodeScalars)
	private static let vowels = Set("aeiouy".unicodeScalars)

	/// What an abbreviation meets.
	public struct Met: Sendable {
		/// Those with the same abbreviation: only one of them would ever be written.
		public fileprivate(set) var taken: [Exchange.Entry] = []
		/// Those that appear before it is whole.
		public fileprivate(set) var shorter: [Exchange.Entry] = []
		/// Those that replace it when the typing goes on.
		public fileprivate(set) var longer: [Exchange.Entry] = []
	}

	/// An abbreviation for a text.
	public struct Proposal: Hashable, Decodable, Sendable {
		public let trigger: String
		public let free: Bool
	}

	private let ends: Set<Unicode.Scalar>
	private let shortest, longest, most, words: Int

	/// - Parameters:
	///   - ends: The characters that end a word.
	///   - shortest: The fewest signs of a proposal, the magic key aside, and `longest` the most.
	///   - most: The most proposals.
	///   - words: How many words give the initials.
	public init(ends: String, shortest: Int, longest: Int, most: Int, words: Int) {
		self.ends = Set(ends.unicodeScalars)
		(self.shortest, self.longest, self.most, self.words) = (shortest, longest, most, words)
	}

	/// Whether a character is part of a word: after it, no hotstring that wants the start of a word begins.
	public static func isInWord(_ c: Unicode.Scalar) -> Bool {
		if opening.contains(c) { return false }
		return !c.isASCII || c == "@" || Cursor.isNamed(c, dash: false)
	}

	public func met(_ candidate: Exchange.Entry, among others: [Exchange.Entry]) -> Met {
		var met = Met()
		if candidate.trigger.isEmpty { return met }
		for other in others where !other.trigger.isEmpty {
			if isSame(candidate, other) {
				met.taken.append(other)
			} else if firesWithin(other, candidate) {
				met.shorter.append(other)
			} else if firesWithin(candidate, other) {
				met.longer.append(other)
			}
		}
		return met
	}

	/// Short abbreviations for a text, those that are free first.
	/// - Parameter suffix: The magic key, or nothing.
	public func proposals(for output: String, suffix: String, among others: [Exchange.Entry]) -> [Proposal] {
		let all = spellings(output).map { spelling in
			let candidate = Exchange.Entry(trigger: spelling + suffix, output: output)
			let isFree = others.allSatisfy { $0.trigger.isEmpty || !isSame(candidate, $0) }
			return Proposal(trigger: candidate.trigger, free: isFree)
		}
		return Array((all.filter(\.free) + all.filter { !$0.free }).prefix(most))
	}

	private func keepsCase(_ entry: Exchange.Entry) -> Bool { entry.flags & Exchange.Flag.sameCase != 0 }

	/// The signs as they are compared, one by one: a whole word in small letters would end on another sigma.
	private func folded(_ text: some Sequence<Unicode.Scalar>, keepsCase: Bool) -> [Scalars] {
		text.map { sign in
			if keepsCase { return [sign] }
			return sign.properties.lowercaseMapping.unicodeScalars.map { $0 == "ς" ? "σ" : $0 }
		}
	}

	private func isSame(_ a: Exchange.Entry, _ b: Exchange.Entry) -> Bool {
		let keepsCase = keepsCase(a) && keepsCase(b)
		return folded(a.trigger.unicodeScalars, keepsCase: keepsCase)
			== folded(b.trigger.unicodeScalars, keepsCase: keepsCase)
	}

	/// Whether `other` is written while the abbreviation of `target` is typed.
	private func firesWithin(_ other: Exchange.Entry, _ target: Exchange.Entry) -> Bool {
		let signs = Scalars(target.trigger)
		let typed = folded(signs, keepsCase: keepsCase(other))
		let asked = folded(other.trigger.unicodeScalars, keepsCase: keepsCase(other))
		let isImmediate = other.flags & Exchange.Flag.immediate != 0
		// One that does not wait is written on its last sign: only what comes before can be written first.
		let last = target.flags & Exchange.Flag.immediate != 0 ? signs.count - 1 : signs.count
		return (0..<last).contains { place in
			if !isImmediate && !ends.contains(signs[place]) { return false }
			let end = isImmediate ? place + 1 : place
			let start = end - asked.count
			guard start >= 0, typed[start..<end].elementsEqual(asked) else { return false }
			return other.flags & Exchange.Flag.word == 0 || start == 0 || !Triggers.isInWord(signs[start - 1])
		}
	}

	/// Whether signs of a kind make words: letters, accents and numbers.
	private static func isWritten(_ kind: Unicode.GeneralCategory) -> Bool {
		switch kind {
		case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .nonspacingMark,
			.spacingMark, .enclosingMark, .decimalNumber, .letterNumber, .otherNumber:
			true
		default: false
		}
	}

	/// The words of a text in small letters and digits without accents.
	private func plain(_ text: String) -> [Scalars] {
		text.unicodeScalars
			.split { !Triggers.isWritten($0.properties.generalCategory) }
			.map { word in
				Scalars(String(word).decomposedStringWithCanonicalMapping.lowercased())
					.filter { ("a"..."z").contains($0) || ("0"..."9").contains($0) }
			}
			.filter { !$0.isEmpty }
	}

	/// The initials, the first word without its vowels, its beginning, then that of two words: the shortest first.
	private func spellings(_ output: String) -> [String] {
		let plain = plain(output)
		guard let first = plain.first else { return [] }
		let bare = first.prefix(1) + first.dropFirst().filter { !Triggers.vowels.contains($0) }
		var all = [plain.prefix(words).map { $0[0] }]
		all += (shortest...longest).map { Array(bare.prefix($0)) }
		all += (shortest...longest).map { Array(first.prefix($0)) }
		if plain.count > 1 { all.append(Array(first.prefix(2) + plain[1].prefix(2))) }
		var seen = Set<Scalars>()
		let kept = all.filter { (shortest...longest).contains($0.count) && seen.insert($0).inserted }
		return (shortest...longest).flatMap { count in kept.filter { $0.count == count } }.map(\.text)
	}
}
