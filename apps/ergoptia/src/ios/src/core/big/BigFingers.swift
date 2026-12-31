// apps/ergoptia/src/ios/src/core/big/BigFingers.swift

import Foundation

/// The view under the fingers: it says where the keys stand, and carries what the fingers did.
public protocol BigFingersHost: AnyObject {
	var model: KeyboardModel { get }
	/// The width of the keyboard, and the lesser side of a key of one unit.
	var width: Float { get }
	var least: Float { get }
	func area(_ key: Key) -> Area

	func press(_ key: Key, _ gesture: BigGesture, on level: Layout.Level?)
	/// Space is written: a finger touched it without moving the cursor.
	func pressSpace(_ key: Key)
	func pressTogether(_ keys: [Key])
	func moveCursor(by characters: Int)
	/// A long press opened something under the finger.
	func opened()
	func redraw()
	/// Calls back after so many seconds, unless what it answers is called before.
	func after(_ seconds: Double, _ then: @escaping () -> Void) -> () -> Void
}

/// The fingers on a board of big keys. One may still slide while the next one falls, so each writes when it lifts, in the
/// order they fell.
public final class BigFingers<Touch: Hashable> {
	public struct Finger {
		public let key: Key
		let start: SIMD2<Float>
		/// When it fell, as iOS dates it: a busy phone handles it later, and a dash would be read as a dot.
		let time: Double
		public internal(set) var stroke: Stroke
		/// The layer a long press opened for this key.
		public internal(set) var level: Layout.Level?
		/// The letters of a key of several, once a long press asks for one of them, and which one the finger is on.
		public internal(set) var letters: [String] = []
		public internal(set) var chosen = 0
		/// The loops it draws, and its line since the last of them.
		public internal(set) var loop: Loop?
		/// Where it went, on a key where that is what counts.
		public internal(set) var line: [SIMD2<Float>] = []
		/// How many characters the cursor is from where it was under it, and whether it moved at all.
		var moved = 0
		var hasMoved = false
		/// When it lifted, while one that fell before is still down.
		var lifted: Double?
	}

	/// The size of each letter of the list that a long press opens, and how far over the key that list stands.
	public static var cell: SIMD2<Float> { SIMD2(46, 54) }
	public static var over: Float { Float(Tuning.Ink.over) }
	/// A point nearer than this to the one before tells nothing.
	private static var near: Float { Float(Tuning.Ink.near) }

	private unowned let host: any BigFingersHost
	/// How far a finger slides on Space for the cursor to move by a character.
	private let cursorStep: Float
	private var fingers: [Touch: Finger] = [:]
	/// Those that fell first come first.
	private var order: [Touch] = []
	/// What ends the wait of each long press.
	private var waits: [Touch: () -> Void] = [:]
	/// The lines of the letter that is being drawn, but for the one under the finger.
	public private(set) var ink: [[SIMD2<Float>]] = []

	public init(_ host: any BigFingersHost, cursorStep: Float) { (self.host, self.cursorStep) = (host, cursorStep) }

	public var all: [Finger] { order.map { fingers[$0]! } }

	/// The finger that is on a key.
	public func finger(on key: Key) -> Finger? { all.last { $0.lifted == nil && $0.key.x == key.x && $0.key.y == key.y } }

	private var model: KeyboardModel { host.model }

	// ======= Falling =======

	/// - Returns: Whether this key is one of those that write: the others work as on any board.
	public func land(_ touch: Touch, _ key: Key, _ at: SIMD2<Float>, time: Double) -> Bool {
		guard let big = model.big, key.kind == .character || key.kind == .space else { return false }
		let least = Float(model.settings.number("bigSlide")) / 100 * host.least
		var finger = Finger(key: key, start: at, time: time, stroke: Stroke(x: at.x, y: at.y, least: least))
		let area = key.kind == .character ? big.area(model.value(key)) : nil
		if area != nil { finger.line = [at] }
		if case .loops(let ring) = area {
			let place = host.area(key)
			finger.loop = Loop(ring, center: place.middle, rest: model.loopRest(in: place), at: at)
		}
		fingers[touch] = finger
		order.append(touch)
		model.bigKeysTouched(true)
		host.redraw()
		if case .draws = area {
			// The letter goes on: its end must not come under the finger.
			host.press(key, .landed, on: nil)
		} else if area == nil, key.kind == .character, !Signal.isOne(model.value(key)) {
			waits[touch] = host.after(Double(model.settings.number("hold")) / 1000) { [weak self] in self?.hold(touch) }
		}
		return true
	}

	private func stopWaiting(_ touch: Touch) { waits.removeValue(forKey: touch)?() }

	/// A long press tells the letters of a key apart, or opens AltGr for it.
	private func hold(_ touch: Touch) {
		waits[touch] = nil
		var finger = fingers[touch]!
		finger.letters = model.certain(finger.key)
		if finger.letters.isEmpty {
			guard model.value(finger.key, on: .altgr)?.isEmpty == false else { return }
			finger.level = .altgr
		} else {
			finger.chosen = choice(finger, at: finger.start.x)
		}
		fingers[touch] = finger
		host.opened()
		host.redraw()
	}

	/// Where the list of the letters of a key stands.
	public func list(_ finger: Finger) -> Area {
		let place = host.area(finger.key)
		let cell = Self.cell
		let width = cell.x * Float(finger.letters.count)
		return Area(
			left: max(0, min(host.width - width, place.middle.x - width / 2)), top: max(0, place.top - cell.y - Self.over), width: width,
			height: cell.y)
	}

	private func choice(_ finger: Finger, at x: Float) -> Int {
		max(0, min(finger.letters.count - 1, Int((x - list(finger).left) / Self.cell.x)))
	}

	// ======= Moving =======

	/// - Parameter points: What the finger did since the last picture: a circle drawn in two of them would else be a line. Nothing
	///   asks for it on another key.
	public func move(_ touch: Touch, _ points: @autoclosure () -> [SIMD2<Float>]) -> Bool {
		guard fingers[touch] != nil else { return false }
		follow(touch, points())
		return true
	}

	private func follow(_ touch: Touch, _ points: [SIMD2<Float>]) {
		guard let last = points.last else { return }
		var finger = fingers[touch]!
		if !finger.letters.isEmpty {
			finger.chosen = choice(finger, at: last.x)
			fingers[touch] = finger
			return host.redraw()
		}
		var ended: [Int?] = []
		for at in points {
			finger.stroke.to(x: at.x, y: at.y)
			if let end = finger.line.last, Stroke.length(at.x - end.x, at.y - end.y) >= Double(Self.near) { finger.line.append(at) }
			let loops = finger.loop?.to(at) ?? []
			if !loops.isEmpty { finger.line = [at] }
			ended += loops
		}
		if finger.stroke.hasLeft { stopWaiting(touch) }
		if finger.key.kind == .space, model.settings.flag("glide") {
			let steps = Int((last.x - finger.start.x) / cursorStep)
			if steps != finger.moved { host.moveCursor(by: steps - finger.moved) }
			finger.moved = steps
			if steps != 0 { finger.hasMoved = true }
		}
		fingers[touch] = finger
		// Each loop writes when it ends, while the finger goes on.
		for loop in ended { host.press(finger.key, .looped(loop), on: nil) }
		host.redraw()
	}

	// ======= Lifting =======

	public func lift(_ touch: Touch, _ at: SIMD2<Float>, time: Double) -> Bool {
		guard fingers[touch] != nil else { return false }
		follow(touch, [at])
		stopWaiting(touch)
		fingers[touch]?.lifted = time
		if model.big?.board.way?.isTogether == true { together() } else { writeOut() }
		left()
		return true
	}

	/// The silence that ends a letter begins once no finger is left, after what the last one wrote.
	private func left() {
		if order.isEmpty { model.bigKeysTouched(false) }
		host.redraw()
	}

	/// Writes what the fingers that lifted did, up to the first one still down.
	private func writeOut() {
		while let first = order.first, fingers[first]?.lifted != nil { write(first) }
	}

	/// The keys pressed together are one signal, once the last finger lifts.
	private func together() {
		guard all.allSatisfy({ $0.lifted != nil }) else { return }
		let keys = all.map(\.key).filter { Signal.isOne(model.value($0)) }
		if keys.isEmpty { return writeOut() }
		(fingers, order) = ([:], [])
		host.pressTogether(keys)
	}

	private func write(_ touch: Touch) {
		let finger = remove(touch)
		let key = finger.key
		if key.kind == .space {
			if !finger.hasMoved { host.pressSpace(key) }
		} else if !finger.letters.isEmpty {
			host.press(key, .certain(finger.letters[finger.chosen]), on: nil)
		} else if let loop = finger.loop {
			if loop.ends { host.press(key, .lifted, on: nil) }
		} else if !finger.line.isEmpty {
			ink.append(finger.line)
			host.press(key, .drew(finger.line), on: nil)
		} else {
			// Only a line is written before the finger lifts.
			let held = Int((finger.lifted! - finger.time) * 1000)
			host.press(key, .stroke(finger.stroke, held: held), on: finger.level)
		}
	}

	private func remove(_ touch: Touch) -> Finger {
		order.removeAll { $0 == touch }
		return fingers.removeValue(forKey: touch)!
	}

	/// iOS took the finger for itself: what it did is not written, but a letter it was drawing still ends.
	public func cancel(_ touch: Touch) -> Bool {
		guard let finger = fingers[touch] else { return false }
		stopWaiting(touch)
		if finger.loop == nil, !finger.line.isEmpty { write(touch) } else { _ = remove(touch) }
		if model.big?.board.way?.isTogether != true {
			writeOut()
		} else if all.allSatisfy({ $0.lifted != nil }) {
			// The keys that had lifted waited for this one: they would else be part of the next letter.
			(fingers, order) = ([:], [])
		}
		left()
		return true
	}

	/// Lets go of the lines of a letter once it is read.
	public func dry() {
		guard !ink.isEmpty, model.big?.isInking != true else { return }
		ink = []
		host.redraw()
	}
}
