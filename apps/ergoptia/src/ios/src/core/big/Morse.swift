// apps/ergoptia/src/ios/src/core/big/Morse.swift

/// The Morse code of the ITU, on one key or two. A silence ends the letter (Morse.java).
final class Morse: Way {
	/// A text and what writes it.
	fileprivate struct Sign: Decodable, Sendable {
		let text, code: String
	}

	/// The code, as both phones read it.
	struct Code: Decodable, Sendable {
		private let signs, more: [Sign]

		/// The letters and the digits first, then what has a code besides.
		fileprivate var all: [Sign] { signs + more }

		/// What a code writes, or nil.
		func text(_ code: String) -> String? { all.first { $0.code == code }?.text }

		/// How each text is written, for who learns.
		var guide: [(text: String, how: String)] { all.map { ($0.text, Morse.drawn($0.code)) } }
	}

	static let dot = "."
	static let dash = "-"
	/// The longest sign has six signals: more are no letter, whatever follows.
	private static let most = Tuning.Morse.most
	/// How many of the letters that begin so are shown.
	private static let next = Tuning.Morse.next
	/// The sound of a dot, in milliseconds, a dash being three of them.
	private static let beep = Tuning.Morse.beep
	/// What stands between a code and what it writes.
	private static let gap = "   "

	private let code: Code
	private let silence: Int
	private let isHeard: Bool
	private let pause: Pause
	private weak var host: WayHost?
	private var waiting = ""

	/// - Parameters:
	///   - silence: How long ends a letter, in milliseconds.
	///   - isHeard: Whether each signal makes its sound.
	init(_ code: Code, silence: Int, isHeard: Bool, pause: Pause, host: WayHost) {
		(self.code, self.silence, self.isHeard, self.pause, self.host) = (code, silence, isHeard, pause, host)
	}

	/// With the signs one reads: « · – ».
	static func drawn(_ code: String) -> String {
		code.map { $0 == "." ? "·" : $0 == "-" ? "–" : String($0) }.joined(separator: " ")
	}

	static func spoken(_ signal: String) -> String { signal == dot ? "Point" : "Trait" }

	private func wait() {
		pause.wait(silence) { [weak self] in
			self?.end()
			self?.host?.ended()
		}
	}

	func takes(_ signal: String) {
		pause.stop()
		waiting += signal
		if isHeard { host?.sounds(signal == Morse.dash ? 3 * Morse.beep : Morse.beep) }
		if waiting.count > Morse.most {
			clear()
			host?.refused()
			return
		}
		wait()
	}

	func back() -> Bool {
		if waiting.isEmpty { return false }
		pause.stop()
		waiting.removeLast()
		if !waiting.isEmpty { wait() }
		return true
	}

	func end() {
		pause.stop()
		if waiting.isEmpty { return }
		let text = code.text(waiting)
		waiting = ""
		if let text { host?.wrote(text) } else { host?.refused() }
	}

	func clear() {
		pause.stop()
		waiting = ""
	}

	var offers: [String] {
		if waiting.isEmpty { return [] }
		let now = Morse.drawn(waiting) + (code.text(waiting).map { Morse.gap + $0 } ?? "")
		// The shortest codes come first: those are the letters met the most.
		let longer = (waiting.count + 1..<Morse.most + 1).lazy.flatMap { length in
			self.code.all.filter { $0.code.count == length && $0.code.hasPrefix(self.waiting) }
		}
		return [now] + longer.prefix(Morse.next).map { Morse.drawn($0.code) + Morse.gap + $0.text }
	}
}
