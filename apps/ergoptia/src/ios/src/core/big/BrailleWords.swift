// apps/ergoptia/src/ios/src/core/big/BrailleWords.swift

/// The words of the phone, for a way that hesitates between two of them.
protocol KnownWords: AnyObject {
	/// Whether they are read yet.
	var isReady: Bool { get }
	/// How likely a word in small letters is, 0 when it does not exist.
	func likely(_ word: String) -> Int
}

/// Reads a word of contracted braille, whose cells are letters, groups of letters or whole words by what stands around
/// them. Like BrailleWords.java, a port of braille-words.cjs, which says why; both replay its cases.
final class BrailleWords {
	private typealias Cell = BrailleCode.Cell
	private typealias Cells = [BrailleCode.Cell]

	private static let vowels = Set("aeiouyàâäéèêëîïôöùûüœæ")
	/// Fewer cells than this are a sign of their own, which takes no ending and joins no other word.
	private static let joined = Tuning.Braille.joined

	private let code: BrailleCode
	private let more: BrailleCode.Contractions
	/// Those of the line these cells go to, which holds this reader.
	private weak var known: KnownWords?
	/// Whether the words may be asked: not before they are read.
	private var isReady = false
	/// What the cells of a part mean: its several readings ask it again and again.
	private var parts: [Cells: String?] = [:]

	/// Nil for a code without contractions, whose cells are read one by one.
	init?(_ code: BrailleCode, known: KnownWords) {
		guard let more = code.contractions else { return nil }
		(self.code, self.more, self.known) = (code, more, known)
	}

	/// With a capital to its first letter.
	static func title(_ text: String) -> String {
		guard let at = text.firstIndex(where: \.isLetter) else { return text }
		return text[..<at] + Casing.upper(String(text[at])) + text[text.index(after: at)...]
	}

	private static func isLetters(_ text: String) -> Bool { !text.isEmpty && text.allSatisfy(\.isLetter) }

	private func likely(_ text: String?) -> Int { isReady ? text.flatMap { known?.likely(Casing.lower($0)) } ?? 0 : 0 }

	/// The likelier of two texts, the first when neither is a word.
	private func likelier(_ best: String?, _ text: String?) -> String? { likely(text) > likely(best) ? text : best }

	/// The text of the cells between two spaces, or nil when they have none.
	func read(_ cells: [BrailleCode.Cell]) -> String? {
		isReady = known?.isReady ?? false
		parts.removeAll(keepingCapacity: true)
		return part(cells)
	}

	private func part(_ cells: Cells) -> String? {
		if let read = parts[cells] { return read }
		let text = more.words[cells] ?? code.pairs[cells] ?? closed(cells) ?? opened(cells)
		parts[cells] = .some(text)
		return text
	}

	/// The sign that ends the text of these cells, unless the word needs its cell.
	private func closed(_ cells: Cells) -> String? {
		for close in more.closes where cells.count > close.cells.count && cells.suffix(close.cells.count).elementsEqual(close.cells) {
			guard let before = part(cells.dropLast(close.cells.count)) else { continue }
			if close.cells.count == 1, more.groups[close.cells[0]] != nil, isInWord(cells, before) { continue }
			return before + close.text
		}
		return nil
	}

	/// Whether the last cell belongs to the word: « musicien », not « musici? ».
	private func isInWord(_ cells: Cells, _ before: String) -> Bool {
		let word = likely(plain(cells))
		return before.count < BrailleWords.joined ? word > 0 : word > likely(before)
	}

	/// What stands before the first letter: a sign, capitals, the sign of the letters or of the numbers.
	private func opened(_ cells: Cells) -> String? {
		guard let first = cells.first, cells.count > 1 else { return inside(cells) }
		let rest = Cells(cells.dropFirst())
		if let signed = signed(cells) { return signed }
		if let sign = code.opens[first] { return part(rest).map { sign + $0 } }
		if first == code.number, code.digits[rest[0]] != nil { return numbered(rest) }
		if first == code.letter { return rest[0] == code.letter ? opened(rest) : spelled(rest) ?? grouped(rest) }
		if first == more.emphasis { return part(rest) }
		if first != code.capital { return inside(cells) }
		if rest[0] != code.capital { return named(rest).map(BrailleWords.title) }
		return rest.count == 1 ? nil : named(Cells(rest.dropFirst())).map(Casing.upper)
	}

	/// What follows a sign of two cells: « €50 ».
	private func signed(_ cells: Cells) -> String? {
		guard cells.count > 2, let sign = code.pairs[Cells(cells.prefix(2))], !BrailleWords.isLetters(sign) else { return nil }
		// « bleu » begins with the cells of « € ».
		if more.groups[cells[0]] != nil, let word = plain(cells), !isReady || likely(word) > 0 { return nil }
		return part(Cells(cells.dropFirst(2))).map { sign + $0 }
	}

	/// After a capital: a name, which nothing abbreviates, unless the contracted word is known.
	private func named(_ cells: Cells) -> String? {
		let text = part(cells)
		if !isReady || !more.spelledNames || likely(text) > 0 { return text }
		return spelled(cells) ?? text
	}

	/// Letter by letter.
	private func spelled(_ cells: Cells) -> String? {
		guard let first = cells.first else { return "" }
		if cells.count > 1, first == code.capital, code.letters[first] == nil {
			let isAll = cells[1] == first
			return spelled(Cells(cells.dropFirst(isAll ? 2 : 1))).map(isAll ? Casing.upper : BrailleWords.title)
		}
		var text = ""
		for cell in cells {
			guard let letter = code.letters[cell] else { return nil }
			text += letter
		}
		return text
	}

	/// Digits, up to the cell that is none.
	private func numbered(_ cells: Cells) -> String? {
		var text = ""
		var at = 0
		while at < cells.count {
			if let digit = code.digits[cells[at]] {
				text += digit
			} else if let mark = code.letters[cells[at]], [",", "."].contains(mark), at + 1 < cells.count, code.digits[cells[at + 1]] != nil {
				text += mark
			} else {
				break
			}
			at += 1
		}
		let rest = Cells(cells[at...])
		if rest.isEmpty { return text }
		let after = more.closes.first { $0.cells == rest }?.text ?? code.pairs[rest]
			?? (rest[0] == code.letter ? spelled(Cells(rest.dropFirst())) : part(rest))
		return after.map { text + $0 }
	}

	/// A word, or several held by a hyphen or an apostrophe.
	private func inside(_ cells: Cells) -> String? {
		for at in cells.indices.dropFirst().dropLast() {
			if let parts = divided(cells, at) { return parts }
			let (before, after) = (Cells(cells[..<at]), Cells(cells[(at + 1)...]))
			switch code.letters[cells[at]] {
			case "'": return elided(before, after)
			case "-" where at > 1 || !more.prefixes.contains(cells[0]):
				guard let before = part(before), let after = part(after) else { return nil }
				return "\(before)-\(after)"
			default: break
			}
		}
		return plain(cells)
	}

	/// « and/or », « McDonald »: a sign or a capital within the word, where the code leaves its cell free.
	private func divided(_ cells: Cells, _ at: Int) -> String? {
		let cell = cells[at]
		if code.letters[cell] != nil || more.groups[cell]?.contains(where: { isAt($0, cells, at) }) == true { return nil }
		let sign = code.pairs[Cells(cells[at...(at + 1)])]
		if sign == nil, cell != code.capital { return nil }
		let start = Cells(cells[..<at])
		let end = Cells(cells[(sign == nil ? at : at + 2)...])
		guard !end.isEmpty, let before = start.count < BrailleWords.joined ? grouped(start) : part(start), let after = part(end) else { return nil }
		return before + (sign ?? "") + after
	}

	/// Both sides of an apostrophe.
	private func elided(_ before: Cells, _ after: Cells) -> String? {
		let start: String?
		let rest: String?
		if more.isElided {
			// « lorsqu’il »: the sign of the word has lost its last letter.
			let word = more.words[before].flatMap { $0.last == "e" ? String($0.dropLast()) : nil }
			start = more.shorts[before] ?? word ?? plain(before)
			rest = part(after)
		} else {
			let end = spelled(after)
			for own in more.owns where own.after == end && before.count > own.before.count {
				let size = before.count - own.before.count
				// « that’s », « couldn’t »: the sign of the word stays in front of these alone.
				if let word = more.words[Cells(before[..<size])], spelled(Cells(before[size...])) == own.before {
					return "\(word)\(own.before)'\(own.after)"
				}
			}
			start = grouped(before)
			rest = end ?? grouped(after)
		}
		guard let start, let rest else { return nil }
		return "\(start)'\(rest)"
	}

	/// One word without any sign around it.
	private func plain(_ cells: Cells) -> String? {
		if let word = more.words[cells] { return word }
		let grouped = grouped(cells)
		var best = ended(cells) ?? grouped
		if !isReady { return best }
		best = joined(cells, likelier(best, grouped))
		// The same word with one cell read as its letter.
		for at in cells.indices where more.groups[cells[at]] != nil { best = likelier(best, self.grouped(cells, asLetter: at)) }
		return best
	}

	/// The sign of a word with an ending.
	private func ended(_ cells: Cells) -> String? {
		for ending in more.endings {
			let size = cells.count - ending.cells.count
			guard size >= BrailleWords.joined, cells[size...].elementsEqual(ending.cells), let word = more.words[Cells(cells[..<size])],
				word.hasSuffix(ending.after), BrailleWords.isLetters(word)
			else { continue }
			return word.dropLast(ending.after.count) + ending.text
		}
		return nil
	}

	private func isAt(_ group: BrailleCode.Group, _ cells: Cells, _ at: Int) -> Bool { cells[at...].starts(with: group.cells) }

	/// Whether a group may stand at a place, `after` being the text that follows it.
	private func stands(_ group: BrailleCode.Group, _ cells: Cells, _ at: Int, _ after: String) -> Bool {
		let isLeft: Bool
		switch group.left {
		case .any: isLeft = true
		case .start: isLeft = at == 0
		case .after: isLeft = at > 0
		case .prefix: isLeft = at == 0 || (at == 1 && more.prefixes.contains(cells[0]))
		}
		return isLeft && group.right.contains { follows($0, after) }
	}

	private func follows(_ kind: BrailleCode.Right, _ after: String) -> Bool {
		switch (kind, after.first) {
		case (.any, _): return true
		case (.end, _): return after.isEmpty || after == more.plural
		case (_, nil): return false
		case (.letter, _): return true
		case (.vowel, let first?): return BrailleWords.vowels.contains(first)
		case (.consonant, let first?): return !BrailleWords.vowels.contains(first)
		case (.one(let letters), let first?): return letters.contains(first)
		}
	}

	/// The word by the first meaning each cell may have there, before `tail`.
	/// - Parameter place: A cell read as its letter.
	private func grouped(_ cells: Cells, asLetter place: Int? = nil, tail: String = "") -> String? {
		var texts = [String?](repeating: nil, count: cells.count) + [tail]
		for at in cells.indices.reversed() {
			let group = at == place ? nil : more.groups[cells[at]]?.first { group in
				guard isAt(group, cells, at), let after = texts[at + group.cells.count] else { return false }
				return stands(group, cells, at, after)
			}
			if let group {
				texts[at] = group.text + texts[at + group.cells.count]!
			} else if let after = texts[at + 1], let letter = code.letters[cells[at]] {
				texts[at] = letter + after
			}
		}
		return texts[0]
	}

	/// The likelier of a word and of those made of the sign of a word beside other letters.
	private func joined(_ cells: Cells, _ word: String?) -> String? {
		var best = word
		for at in cells.indices.dropFirst() {
			let (before, after) = (Cells(cells[..<at]), Cells(cells[at...]))
			if let end = sign(after) { best = likelier(best, grouped(before, tail: end)) }
			if let start = sign(before) { best = likelier(best, grouped(after).map { start + $0 }) }
		}
		return best
	}

	private func sign(_ cells: Cells) -> String? { cells.count < BrailleWords.joined ? nil : more.words[cells] ?? ended(cells) }
}
