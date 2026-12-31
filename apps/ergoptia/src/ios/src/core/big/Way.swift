// apps/ergoptia/src/ios/src/core/big/Way.swift

/// The ways to write whose keys are only a part of a letter, or that go over the keys, as the boards name them.
public enum WayKind: String, Decodable, Sendable {
	case morse, braille, chords, loops, pen, scan

	/// Whether the keys pressed together are one signal.
	public var isTogether: Bool { self == .braille || self == .chords }

	/// Reads what the signals of a board mean, which stands in its file: a keyboard only ever holds those it writes with.
	/// Braille has none there, since the settings choose its code.
	func read<Name: CodingKey>(_ box: KeyedDecodingContainer<Name>, _ name: Name) throws -> Signals? {
		switch self {
		case .morse: return .morse(try box.decode(Morse.Code.self, forKey: name))
		case .chords: return .chords(try box.decode(Chords.Table.self, forKey: name))
		case .loops: return .loops(try box.decode(Loops.Table.self, forKey: name))
		case .pen: return .pen(try box.decode(PenNet.self, forKey: name))
		case .braille, .scan: return nil
		}
	}
}

/// What the signals of a board mean.
enum Signals: Sendable {
	case morse(Morse.Code)
	case braille(BrailleCode)
	case chords(Chords.Table)
	case loops(Loops.Table)
	case pen(PenNet)
}

/// A silence that ends a letter, or a light that waits before it moves. The screen makes them, and a test its own.
public protocol Pause: AnyObject {
	/// Calls back after so many milliseconds; asking again puts off what was asked before.
	func wait(_ milliseconds: Int, _ then: @escaping () -> Void)
	func stop()
}

/// Never calls back: for a keyboard that is only shown.
public final class NoPause: Pause {
	public init() {}
	public func wait(_ milliseconds: Int, _ then: @escaping () -> Void) {}
	public func stop() {}
}

/// The silence that ends a letter. It runs while no finger is on the board: a key pressed slowly is no silence.
final class Rest: Pause {
	private let pause: Pause
	private var waiting: (milliseconds: Int, then: () -> Void)?
	private var isTouched = false

	init(_ pause: Pause) { self.pause = pause }

	func wait(_ milliseconds: Int, _ then: @escaping () -> Void) {
		waiting = (milliseconds, then)
		start()
	}

	func stop() {
		waiting = nil
		pause.stop()
	}

	/// A finger is on the board, or the last one left it: the silence then begins.
	func touched(_ isTouched: Bool) {
		guard isTouched != self.isTouched else { return }
		self.isTouched = isTouched
		pause.stop()
		start()
	}

	private func start() {
		guard !isTouched, let waiting else { return }
		pause.wait(waiting.milliseconds) { [weak self] in
			self?.waiting = nil
			waiting.then()
		}
	}
}

/// Who gets what was written.
protocol WayHost: AnyObject {
	func wrote(_ text: String)
	/// Signals that are no letter were let go.
	func refused()
	/// A silence ended a letter: nothing the user pressed says so.
	func ended()
	/// Something is heard for a signal, for so many milliseconds.
	func sounds(_ milliseconds: Int)
}

/// A way to write whose keys are only a part of a letter: the dot of the Morse code, a point of braille. The board gives
/// signals, and this makes letters of them (Way.java).
protocol Way: AnyObject {
	/// One more signal.
	func takes(_ signal: String)
	/// Takes the last signal back; false when none waits.
	func back() -> Bool
	/// Ends the letter now: another key follows.
	func end()
	/// Lets go of what waits: the field changed.
	func clear()
	/// What the signals mean so far, then what they may become; nothing while none waits.
	var offers: [String] { get }
}

/// The values of a layout that are signals, and not texts.
public enum Signal {
	/// Comes before a signal in a layout.
	private static let mark: Character = "\u{3}"
	/// The one key whose signal depends on how long it is pressed.
	private static let pressed = "_"

	public static func isOne(_ value: String?) -> Bool { value.map { $0.count > 1 && $0.first == mark } ?? false }

	/// Whether how long the key is pressed says which signal it is.
	static func isTimed(_ value: String) -> Bool { of(value) == pressed }

	/// The signal of a value.
	static func of(_ value: String) -> String { String(value.dropFirst()) }

	/// The value of a key for a signal already known.
	static func value(_ signal: String) -> String { "\(mark)\(signal)" }

	/// The value of a key once it is known how long it was pressed.
	/// - Parameter dash: From how many milliseconds a press is a dash.
	static func value(_ value: String, held milliseconds: Int, dash: Int) -> String {
		isTimed(value) ? self.value(milliseconds < dash ? Morse.dot : Morse.dash) : value
	}

	/// How a signal is drawn, but for the fingers of the chords, which show their letter.
	static func drawn(_ value: String) -> String {
		let signal = of(value)
		if Pen.draws(value) { return Pen.drawn(signal) }
		if Loops.draws(value) { return "↻" }
		return signal == pressed ? "·  –" : Morse.drawn(signal)
	}

	/// What a screen reader says of a key.
	static func spoken(_ value: String) -> String {
		let signal = of(value)
		if Pen.draws(value) { return Pen.spoken(signal) }
		if Loops.draws(value) { return Loops.spoken(value) }
		if signal == pressed { return Texts.Morse.key }
		return signal.first?.isNumber == true ? "Point \(signal)" : Morse.spoken(signal)
	}
}
