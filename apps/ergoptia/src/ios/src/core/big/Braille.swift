// apps/ergoptia/src/ios/src/core/big/Braille.swift

/// French braille of six dots, uncontracted: the fingers that press together make a cell (Braille.java).
final class Braille: Way {
	private struct Sign: Decodable, Sendable {
		let text, dots: String
	}

	/// The cells, as both phones read them.
	struct Cells: Decodable, Sendable {
		/// The cell that announces digits, the one that announces a capital, and the one that ends the digits.
		let number, capital, letter: String
		private let letters, digits, pairs: [Sign]

		func letter(_ cell: String) -> String? { letters.first { $0.dots == cell }?.text }
		func digit(_ cell: String) -> String? { digits.first { $0.dots == cell }?.text }
		/// What two cells write together.
		func sign(_ first: String, _ second: String) -> String? { pairs.first { $0.dots == "\(first) \(second)" }?.text }
		/// Whether a sign of two cells begins so.
		func begins(_ cell: String) -> Bool { pairs.contains { $0.dots.hasPrefix("\(cell) ") } }

		/// How each text is written, for who learns.
		var guide: [(text: String, how: String)] {
			func points(_ cell: String) -> String { (cell.count == 1 ? "point " : "points ") + Braille.points(cell) }
			return letters.map { ($0.text, points($0.dots)) }
				+ digits.map { ($0.text, Texts.Braille.after.with("sign", points(number)).with("dots", points($0.dots))) }
				+ pairs.map { sign in (sign.text, sign.dots.split(separator: " ").map { points(String($0)) }.joined(separator: ", puis ")) }
		}
	}

	private let cells: Cells
	private let silence: Int
	private let pause: Pause
	private weak var host: WayHost?
	private var waiting = ""
	/// The first cell of a sign that has two.
	private var half = ""
	private var isNumber = false
	private var isCapital = false
	private var isAllCapital = false

	/// - Parameter silence: How long the other dots of a cell are waited for, in milliseconds: 0 when all come together.
	init(_ cells: Cells, silence: Int, pause: Pause, host: WayHost) {
		(self.cells, self.silence, self.pause, self.host) = (cells, silence, pause, host)
	}

	func takes(_ signal: String) {
		pause.stop()
		// The dots in their order, each once.
		waiting = String(Set(waiting + signal).sorted())
		if silence == 0 { return cell() }
		pause.wait(silence) { [weak self] in
			self?.cell()
			self?.host?.ended()
		}
	}

	/// Reads the cell that is complete.
	private func cell() {
		let cell = waiting
		waiting = ""
		if cell.isEmpty { return }
		if !half.isEmpty {
			let text = cells.sign(half, cell)
			half = ""
			return tell(text)
		}
		if isNumber {
			if let digit = cells.digit(cell) {
				host?.wrote(digit)
				return
			}
			// « 3,5 » and « 12.30 » are one number.
			isNumber = [",", "."].contains(cells.letter(cell))
			if cell == cells.letter {
				return
			}
		}
		if cell == cells.number {
			isNumber = true
		} else if cell == cells.capital {
			// Twice, for all the letters up to the space.
			(isAllCapital, isCapital) = (isCapital, true)
		} else {
			let text = cells.letter(cell)
			if text != nil || !cells.begins(cell) {
				let isUpper = isCapital
				isCapital = isAllCapital
				return tell(isUpper ? text.map(Casing.upper) : text)
			}
			half = cell
		}
	}

	private func tell(_ text: String?) { if let text { host?.wrote(text) } else { host?.refused() } }

	/// Takes back the dots that wait, else the sign announced; a letter written is for the usual Backspace.
	func back() -> Bool {
		pause.stop()
		if waiting.isEmpty, half.isEmpty, !isCapital, !isNumber { return false }
		if waiting.isEmpty { forget() } else { waiting = "" }
		return true
	}

	private func forget() {
		half = ""
		(isNumber, isCapital, isAllCapital) = (false, false, false)
	}

	/// A space or another key ends the numbers and the capitals too.
	func end() {
		pause.stop()
		cell()
		forget()
	}

	func clear() {
		pause.stop()
		waiting = ""
		forget()
	}

	var offers: [String] {
		if !waiting.isEmpty {
			let text = isNumber ? cells.digit(waiting) : cells.letter(waiting)
			return [Braille.points(waiting) + (text.map { "   \($0)" } ?? "")]
		}
		if !half.isEmpty { return [Texts.Braille.pending.with("dots", Braille.points(half))] }
		if isNumber { return ["Chiffres"] }
		return isCapital ? [isAllCapital ? "Capitales" : "Majuscule"] : []
	}

	private static func points(_ cell: String) -> String { cell.map(String.init).joined(separator: " ") }
}
