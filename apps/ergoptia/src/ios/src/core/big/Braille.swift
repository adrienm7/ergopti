// apps/ergoptia/src/ios/src/core/big/Braille.swift

/// The text itself, for a way whose signals change what they wrote before.
protocol WayLine: KnownWords {
	/// Whether words are written there: not in an address, nor where only letters are.
	var takesWords: Bool { get }
	var before: String { get }
	/// Puts a text in the place of the end of the line.
	func rewrite(_ end: String, _ text: String)
	/// The capital that comes next.
	var shift: LayerState { get }
}

/// Braille of six dots, in the code the settings choose: the fingers that press together make a cell. Letter by letter, each
/// cell is written as it comes; contracted, a word stands in the text as its cells read so far, and changes with the next
/// one (Braille.java).
final class Braille: Way {
	private typealias Cell = BrailleCode.Cell

	private let code: BrailleCode
	private let silence: Int
	private let pause: Pause
	private weak var host: WayHost?
	private weak var line: WayLine?
	/// Reads whole words; nil when the code has none.
	private let words: BrailleWords?
	/// The cells of the word, what they mean, what they wrote, and the Shift it began with.
	private var cells: [Cell] = []
	private var meant: String?
	private var shown = ""
	private var shift = LayerState.off
	/// The dots pressed so far.
	private var waiting: Cell = 0
	/// The first cells of a sign that has several.
	private var half: [Cell] = []
	private var isNumber = false
	private var isCapital = false
	private var isAllCapital = false
	/// Whether nothing is written yet since the last space: a quotation mark opens there.
	private var isFirst = true

	/// - Parameters:
	///   - silence: How long the other dots of a cell are waited for, in milliseconds: 0 when all come together.
	///   - line: The text the words go to, or nil where only letters are written.
	init(_ code: BrailleCode, silence: Int, pause: Pause, line: WayLine?, host: WayHost) {
		(self.code, self.silence, self.pause, self.line, self.host) = (code, silence, pause, line, host)
		words = line.flatMap { BrailleWords(code, known: $0) }
	}

	func takes(_ signal: String) {
		pause.stop()
		guard let dots = BrailleCode.cell(of: signal) else { preconditionFailure("« \(signal) » is no dot") }
		waiting |= dots
		if silence == 0 { return cell() }
		pause.wait(silence) { [weak self] in
			self?.cell()
			self?.host?.ended()
		}
	}

	/// Reads the cell that is complete.
	private func cell() {
		let cell = waiting
		waiting = 0
		if cell == 0 { return }
		if let words, let line, line.takesWords { return adds(cell, words, line) }
		if !half.isEmpty {
			let sign = half + [cell]
			let text = code.pairs[sign]
			half = text == nil && code.begins(sign) ? sign : []
			if half.isEmpty { tell(text) }
			return
		}
		if isNumber {
			if let digit = code.digits[cell] { return tell(digit) }
			// « 3,5 » and « 12.30 » are one number.
			isNumber = [",", "."].contains(code.letters[cell])
		}
		if isCapital, let dash = code.pairs[[code.capital, cell]] {
			(isCapital, isAllCapital) = (false, false)
			return tell(dash)
		}
		if cell == code.number {
			isNumber = true
		} else if cell == code.letter {
			(isCapital, isAllCapital) = (false, false)
		} else if cell == code.capital {
			// Twice, for all the letters up to the space.
			(isAllCapital, isCapital) = (isCapital, true)
		} else {
			let text = (isFirst ? code.opens[cell] : nil) ?? code.letters[cell]
			if text == nil, code.begins([cell]) {
				half = [cell]
				return
			}
			let isUpper = isCapital
			isCapital = isAllCapital
			tell(isUpper ? text.map(Casing.upper) : text)
		}
	}

	private func tell(_ text: String?) {
		guard let text else {
			host?.refused()
			return
		}
		isFirst = false
		host?.wrote(text)
	}

	/// One more cell of a word.
	private func adds(_ cell: Cell, _ words: BrailleWords, _ line: WayLine) {
		// The cursor moved, or the application changed its text: the cells were those of another word.
		if !line.before.hasSuffix(shown) { drops() }
		if cells.isEmpty { shift = line.shift }
		cells.append(cell)
		shows(words, line)
	}

	/// Writes what the cells read so far; while they mean nothing, what they wrote before stays.
	private func shows(_ words: BrailleWords, _ line: WayLine) {
		meant = cells.isEmpty ? "" : words.read(cells)
		guard var text = meant else { return }
		if shift != .off { text = shift == .locked ? Casing.upper(text) : BrailleWords.title(text) }
		if text == shown { return }
		let same = zip(text, shown).prefix { $0 == $1 }.count
		line.rewrite(String(shown.dropFirst(same)), String(text.dropFirst(same)))
		shown = text
	}

	private func drops() { (cells, meant, shown) = ([], nil, "") }

	/// Takes back the dots that wait, else the last cell of the word, else the sign announced; a letter written is for the
	/// usual Backspace.
	func back() -> Bool {
		pause.stop()
		if waiting != 0 {
			waiting = 0
			return true
		}
		if let words, let line, !cells.isEmpty, line.before.hasSuffix(shown) {
			cells.removeLast()
			shows(words, line)
			return true
		}
		let isAny = !half.isEmpty || isCapital || isNumber
		if isAny { forget() }
		return isAny
	}

	private func forget() {
		half = []
		(isNumber, isCapital, isAllCapital, isFirst) = (false, false, false, true)
		drops()
	}

	/// A space or another key ends the numbers and the capitals too.
	func end() {
		pause.stop()
		cell()
		if !cells.isEmpty, meant == nil { host?.refused() }
		forget()
	}

	func clear() {
		pause.stop()
		waiting = 0
		forget()
	}

	var offers: [String] {
		if waiting != 0 {
			let text = (isNumber ? code.digits : code.letters)[waiting]
			return [BrailleCode.points(waiting) + (text.map { "   \($0)" } ?? "")]
		}
		// The word stands in the text, unless these cells have none.
		if !cells.isEmpty { return meant == nil ? cells.map(BrailleCode.points) : [] }
		if !half.isEmpty { return [Texts.Braille.pending.with("dots", half.map(BrailleCode.points).joined(separator: "  "))] }
		if isNumber { return ["Chiffres"] }
		return isCapital ? [isAllCapital ? "Capitales" : "Majuscule"] : []
	}
}
