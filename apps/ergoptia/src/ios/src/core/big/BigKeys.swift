// apps/ergoptia/src/ios/src/core/big/BigKeys.swift

import ErgoptiDictionary
import Foundation

/// What the big keys ask of the screen, besides what a press does.
public protocol BigKeysScreen: AnyObject {
	/// A silence ended a letter: the text changed, or what waits did.
	func bigKeysChanged()
	/// The light of the scanning moved.
	func bigKeysLit()
	/// What was done is no letter.
	func bigKeysRefused()
	/// Something is heard for a signal, for so many milliseconds.
	func bigKeysSound(_ milliseconds: Int)
}

/// What fingers did on a big key.
public enum BigGesture: Sendable {
	/// A touch, a slide or a circle, and how long the finger stayed, in milliseconds.
	case stroke(Stroke, held: Int)
	/// A letter told for certain, out of those of the key.
	case certain(String)
	/// A side, or the key itself, without a finger that says where it fell: a screen reader pressed it.
	case side(Int?)
	/// A finger begins a line of a letter, then lifts with where it went.
	case landed
	case drew([SIMD2<Float>])
	/// A loop ended, nil when it is no letter; then the finger lifted.
	case looped(Int?)
	case lifted
}

/// The big keys in use: what their gestures write, through a way to write or the words when each touch is no letter yet.
/// The model of the keyboard makes one for a layout that has them, and lets it go with that layout.
public final class BigKeys: WayHost, WayLine, Guess.Host {
	public let board: BigBoard
	/// Writing with one button, on the board made for it.
	public private(set) var scan: Scan?
	private var way: Way?
	private var guess: Guess?
	private let dash: Int
	private let rest: Rest
	private let words: WordService?
	private let typist: Typist
	private weak var target: TextTarget?
	/// Writes a letter that a way made.
	private let write: (String) -> Void
	private let layer: () -> LayerState
	/// A way changed what it wrote: Shift was used, and a capital may come next.
	private let used: () -> Void
	/// Whether Backspace asks for what is written now: it counts its own press.
	private var isErasing = false
	weak var screen: BigKeysScreen?

	/// - Parameters:
	///   - pause: The silences, or the light.
	///   - rows: What the light goes over.
	///   - layer: The Shift of the keyboard.
	init(
		_ board: BigBoard, _ settings: Settings, typist: Typist, target: TextTarget?, pause: Pause, screen: BigKeysScreen?,
		rows: @escaping () -> [[Scan.Target]], layer: @escaping () -> LayerState, used: @escaping () -> Void,
		write: @escaping (String) -> Void
	) {
		(self.board, self.typist, self.target, self.screen) = (board, typist, target, screen)
		(self.layer, self.used, self.write) = (layer, used, write)
		words = typist.words
		dash = settings.number("morseDash")
		rest = Rest(pause)
		switch board.signals {
		case .morse(let code):
			way = Morse(code, silence: settings.number("morsePause"), isHeard: settings.flag("morseSound"), pause: rest, host: self)
		case .braille(let code): way = Braille(code, silence: settings.number("braillePause"), pause: rest, line: self, host: self)
		case .chords(let table): way = Chords(table, host: self)
		case .loops(let table): way = Loops(table, isSpaced: settings.flag("loopSpace"), host: self)
		case .pen(let net):
			way = Pen(net, silence: settings.number("penPause"), pause: rest, likely: { [unowned typist] in typist.nextLetters() }, host: self)
		case nil: precondition(board.way == nil || board.way == .scan, "\(String(describing: board.way)) has no signals")
		}
		if board.way == .scan {
			scan = Scan(step: settings.number("scanStep"), pause: pause, rows: rows) { [weak self] in self?.screen?.bigKeysLit() }
		}
		if board.guesses { guess = Guess(host: self) }
	}

	// ======= What waits =======

	/// What the bar shows of the signals that wait: nothing to tap.
	var offers: [String] { way?.offers ?? [] }
	/// The words of the keys, the one written first, and what they take the place of.
	var guessed: (words: [String], shown: String) { guess.map { ($0.words, $0.shown) } ?? ([], "") }
	/// Whether the word at the cursor is that of the keys: no correction judges it.
	var isGuessing: Bool { guess?.isLive ?? false }

	/// Whether lines were drawn for a letter that is not read yet: they stay in sight.
	public var isInking: Bool { (way as? Pen)?.isOpen ?? false }

	/// Whether a finger is on the board, during which no silence ends a letter.
	func touched(_ isTouched: Bool) { rest.touched(isTouched) }

	/// Another key follows: what waits is a letter of its own.
	func end() { way?.end() }

	/// The field changed: what waits is let go.
	func clear() {
		way?.clear()
		guess?.clear()
	}

	/// What Backspace does before it erases a letter.
	enum Taken {
		case nothing, signal, letter
	}

	func back() -> Taken {
		isErasing = true
		defer { isErasing = false }
		if way?.back() == true { return .signal }
		return guess?.back() == true ? .letter : .nothing
	}

	/// Takes a value that is no text yet.
	/// - Returns: False when it is one, which the usual keys write.
	func takes(_ value: String, time: Double) -> Taken {
		if Signal.isOne(value) {
			way?.takes(Signal.of(value))
			return .signal
		}
		return guess?.takes(value, time: time) == true ? .letter : .nothing
	}

	func draws(_ value: String, _ line: [SIMD2<Float>]) { (way as? Pen)?.takes(Signal.of(value), line) }

	/// The value of a key once the finger left it.
	func held(_ value: String, _ milliseconds: Int) -> String { Signal.isOne(value) ? Signal.value(value, held: milliseconds, dash: dash) : value }

	/// Several keys pressed together are one signal.
	func together(_ values: [String]) { way?.takes(values.map(Signal.of).joined()) }

	// ======= How it looks =======

	/// How a value is drawn when it is no text: the fingers of the chords show the letter each writes alone.
	func drawn(_ value: String) -> String? {
		if Group.isOne(value) { return Group.drawn(value) }
		guard Signal.isOne(value) else { return nil }
		if case .chords(let table) = board.signals { return table.text(Signal.of(value)) ?? "" }
		return Signal.drawn(value)
	}

	func spoken(_ value: String) -> String? {
		if Group.isOne(value) { return Group.letters(value).joined(separator: ", ") }
		guard Signal.isOne(value) else { return nil }
		if case .chords(let table) = board.signals, let finger = Signal.of(value).first {
			return [table.text(String(finger)), Chords.name(finger)].compactMap { $0 }.joined(separator: ", ")
		}
		return Signal.spoken(value)
	}

	/// What a finger does on a key that is no letter by itself.
	public enum Area: Sendable {
		case draws
		case loops(Loop.Ring)
	}

	public func area(_ value: String?) -> Area? {
		guard let value else { return nil }
		if Pen.draws(value) { return .draws }
		if Loops.draws(value), case .loops(let table) = board.signals { return .loops(table.ring) }
		return nil
	}

	/// Whether this key asks for the fingers themselves: to draw, to press it with others, or for a time that tells two signals
	/// apart. A screen reader then gives it the touches.
	public func needsFingers(_ value: String?) -> Bool {
		guard let value, Signal.isOne(value) else { return false }
		return area(value) != nil || board.way?.isTogether == true || Signal.isTimed(value)
	}

	/// The letters around the circle of the loops.
	/// - Parameters:
	///   - half: Half the area.
	///   - rest: The radius of the circle.
	public func face(center: SIMD2<Float>, half: Float, rest: Float) -> LoopFace? {
		guard case .loops(let table) = board.signals else { return nil }
		return LoopFace(table, center: center, half: half, rest: rest)
	}

	// ======= What the ways and the words write with =======

	func wrote(_ text: String) { write(text) }
	func refused() { screen?.bigKeysRefused() }
	func ended() { screen?.bigKeysChanged() }
	func sounds(_ milliseconds: Int) { screen?.bigKeysSound(milliseconds) }

	var before: String { target?.before ?? "" }
	var search: KeySearch? { typist.options.takesWords ? words?.search : nil }
	func found(_ before: String, count: Int) -> [KeySearch.Found] { words?.meant(before, count: count) ?? [] }

	func write(_ removed: Int, _ text: String) {
		typist.moved()
		for _ in 0..<removed { target?.deleteBackward() }
		if !text.isEmpty { target?.insert(text) }
	}

	// ======= The line of a way that reads whole words =======

	/// A field that asks for no correction, as one of a code or of a name, takes each cell as its letter.
	var takesWords: Bool { typist.options.takesWords && typist.options.isProse }
	var shift: LayerState { layer() }
	var isReady: Bool { words != nil }
	func likely(_ word: String) -> Int { words?.likely(word) ?? 0 }

	func rewrite(_ end: String, _ text: String) {
		typist.rewrite(end, text, isKey: !isErasing)
		used()
	}
}

extension BigBoard {
	/// How each text is written with signals, for who learns; nothing on a board whose keys show their letters.
	public var guide: [(text: String, how: String)] {
		switch signals {
		case .morse(let code): return code.guide
		case .braille(let code): return code.guide
		case .chords(let table): return table.guide
		case .loops(let table): return table.guide
		case .pen(let net): return net.letters.map { (String($0), Texts.Pen.how) }
		case nil: return []
		}
	}
}
