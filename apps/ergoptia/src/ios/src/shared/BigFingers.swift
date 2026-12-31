// apps/ergoptia/src/ios/src/shared/BigFingers.swift

import KeyboardCore
import UIKit

extension SIMD2<Float> {
	init(_ point: CGPoint) { self.init(Float(point.x), Float(point.y)) }
}

extension CGPoint {
	init(_ point: SIMD2<Float>) { self.init(x: CGFloat(point.x), y: CGFloat(point.y)) }
}

/// The fingers on a board of big keys. One may still slide while the next one falls, so each writes when it lifts, in the
/// order they fell.
@MainActor
final class BigFingers {
	struct Finger {
		let key: Key
		let start: CGPoint
		/// When it fell, as iOS dates it: a busy phone handles it later, and a dash would be read as a dot.
		let time: Double
		var stroke: Stroke
		/// The layer a long press opened for this key.
		var level: Layout.Level?
		/// The letters of a key of several, once a long press asks for one of them, and which one the finger is on.
		var letters: [String] = []
		var chosen = 0
		/// The loops it draws, and its line since the last of them.
		var loop: Loop?
		/// Where it went, on a key where that is what counts.
		var line: [CGPoint] = []
		/// How many characters the cursor is from where it was under it, and whether it moved at all.
		var moved = 0
		var hasMoved = false
		/// When it lifted, while one that fell before is still down.
		var lifted: Double?
	}

	/// The width of each letter of the list that a long press opens, and how far over the key that list stands.
	static let cell = CGSize(width: 46, height: 54)
	static let over = CGFloat(Tuning.Ink.over)
	/// A point nearer than this to the one before tells nothing.
	private static let near = CGFloat(Tuning.Ink.near)

	private unowned let view: KeyboardView
	private var fingers: [UITouch: Finger] = [:]
	/// Those that fell first come first.
	private var order: [UITouch] = []
	private var timers: [UITouch: Timer] = [:]
	/// The lines of the letter that is being drawn, but for the one under the finger.
	private(set) var ink: [[CGPoint]] = []

	init(_ view: KeyboardView) { self.view = view }

	var all: [Finger] { order.compactMap { fingers[$0] } }

	/// The finger that is on a key.
	func finger(on key: Key) -> Finger? { all.last { $0.lifted == nil && $0.key.x == key.x && $0.key.y == key.y } }

	private var model: KeyboardModel { view.model }

	// ======= Falling =======

	/// - Returns: Whether this key is one of those that write: the others work as on any board.
	func land(_ touch: UITouch, _ key: Key, _ point: CGPoint) -> Bool {
		guard let big = model.big, key.kind == .character || key.kind == .space else { return false }
		let least = CGFloat(model.settings.number("bigSlide")) / 100 * min(view.unit.width, view.unit.height)
		let at = SIMD2(point)
		var finger = Finger(key: key, start: point, time: touch.timestamp, stroke: Stroke(x: at.x, y: at.y, least: Float(least)))
		let area = key.kind == .character ? big.area(model.value(key)) : nil
		switch area {
		case .draws: finger.line = [point]
		case .loops(let ring):
			finger.line = [point]
			finger.loop = Loop(ring, center: SIMD2(view.middle(key)), rest: Float(view.rest(key)), at: at)
		case nil: break
		}
		fingers[touch] = finger
		order.append(touch)
		model.bigKeysTouched(true)
		view.setNeedsDisplay()
		if case .draws = area {
			// The letter goes on: its end must not come under the finger.
			view.press(key, .landed)
		} else if area == nil, key.kind == .character, !Signal.isOne(model.value(key)) {
			let hold = Double(model.settings.number("hold")) / 1000
			timers[touch] = Timer.scheduledTimer(withTimeInterval: hold, repeats: false) { [weak self] _ in
				MainActor.assumeIsolated { self?.hold(touch) }
			}
		}
		return true
	}

	/// A long press tells the letters of a key apart, or opens AltGr for it.
	private func hold(_ touch: UITouch) {
		guard var finger = fingers[touch], finger.lifted == nil else { return }
		finger.letters = model.certain(finger.key)
		if finger.letters.isEmpty {
			guard model.value(finger.key, on: .altgr)?.isEmpty == false else { return }
			finger.level = .altgr
		} else {
			finger.chosen = choice(finger, at: finger.start.x)
		}
		fingers[touch] = finger
		view.delegate?.keyboardViewFeels(view, .opened)
		view.setNeedsDisplay()
	}

	/// Where the list of the letters of a key stands.
	func list(_ finger: Finger) -> CGRect {
		let frame = view.frame(finger.key)
		let width = BigFingers.cell.width * CGFloat(finger.letters.count)
		let left = max(0, min(view.bounds.width - width, frame.midX - width / 2))
		return CGRect(x: left, y: max(0, frame.minY - BigFingers.cell.height - BigFingers.over), width: width, height: BigFingers.cell.height)
	}

	private func choice(_ finger: Finger, at x: CGFloat) -> Int {
		max(0, min(finger.letters.count - 1, Int((x - list(finger).minX) / BigFingers.cell.width)))
	}

	// ======= Moving =======

	func move(_ touch: UITouch, _ event: UIEvent?) -> Bool {
		guard fingers[touch] != nil else { return false }
		// What the finger did since the last picture: a circle drawn in two of them would else be a line.
		follow(touch, (event?.coalescedTouches(for: touch) ?? [touch]).map { $0.location(in: view) })
		return true
	}

	private func follow(_ touch: UITouch, _ points: [CGPoint]) {
		guard var finger = fingers[touch], let last = points.last else { return }
		if !finger.letters.isEmpty {
			finger.chosen = choice(finger, at: last.x)
			fingers[touch] = finger
			return view.setNeedsDisplay()
		}
		var ended: [Int?] = []
		for point in points {
			let at = SIMD2(point)
			finger.stroke.to(x: at.x, y: at.y)
			if let end = finger.line.last, hypot(point.x - end.x, point.y - end.y) >= BigFingers.near { finger.line.append(point) }
			let loops = finger.loop?.to(at) ?? []
			if !loops.isEmpty { finger.line = [point] }
			ended += loops
		}
		if finger.stroke.hasLeft { timers.removeValue(forKey: touch)?.invalidate() }
		if finger.key.kind == .space, model.settings.flag("glide") {
			let steps = Int((last.x - finger.start.x) / KeyboardView.cursorStep)
			if steps != finger.moved { view.delegate?.keyboardView(view, movesCursorBy: steps - finger.moved) }
			finger.moved = steps
			if steps != 0 { finger.hasMoved = true }
		}
		fingers[touch] = finger
		// Each loop writes when it ends, while the finger goes on.
		for loop in ended { view.press(finger.key, .looped(loop)) }
		view.setNeedsDisplay()
	}

	// ======= Lifting =======

	func lift(_ touch: UITouch) -> Bool {
		guard fingers[touch] != nil else { return false }
		follow(touch, [touch.location(in: view)])
		timers.removeValue(forKey: touch)?.invalidate()
		fingers[touch]?.lifted = touch.timestamp
		if model.big?.board.way?.isTogether == true { together() } else { writeOut() }
		left()
		view.setNeedsDisplay()
		return true
	}

	/// The silence that ends a letter begins once no finger is left, after what the last one wrote.
	private func left() {
		if order.isEmpty { model.bigKeysTouched(false) }
	}

	/// Writes what the fingers that lifted did, up to the first one still down.
	private func writeOut() {
		while let first = order.first, fingers[first]?.lifted != nil { write(first) }
	}

	/// The keys pressed together are one signal, once the last finger lifts.
	private func together() {
		guard order.allSatisfy({ fingers[$0]?.lifted != nil }) else { return }
		let keys = all.map(\.key).filter { Signal.isOne(model.value($0)) }
		if keys.isEmpty { return writeOut() }
		fingers = [:]
		order = []
		view.delegate?.keyboardView(view, pressedTogether: keys)
	}

	private func write(_ touch: UITouch) {
		order.removeAll { $0 === touch }
		guard let finger = fingers.removeValue(forKey: touch) else { return }
		view.acts(touch, finger.letters.isEmpty ? .key : .hold) { write(finger) }
	}

	private func write(_ finger: Finger) {
		let key = finger.key
		if key.kind == .space {
			if !finger.hasMoved { view.delegate?.keyboardView(view, pressed: key, on: nil, touch: nil) }
		} else if !finger.letters.isEmpty {
			view.press(key, .certain(finger.letters[finger.chosen]))
		} else if let loop = finger.loop {
			if loop.ends { view.press(key, .lifted) }
		} else if !finger.line.isEmpty {
			ink.append(finger.line)
			view.press(key, .drew(finger.line.map { SIMD2($0) }))
		} else {
			let held = Int(((finger.lifted ?? finger.time) - finger.time) * 1000)
			view.press(key, .stroke(finger.stroke, held: held), on: finger.level)
		}
	}

	/// iOS took the finger for itself: what it did is not written, but a letter it was drawing still ends.
	func cancel(_ touch: UITouch) -> Bool {
		guard let finger = fingers[touch] else { return false }
		timers.removeValue(forKey: touch)?.invalidate()
		if finger.loop == nil, !finger.line.isEmpty {
			write(touch)
		} else {
			fingers[touch] = nil
			order.removeAll { $0 === touch }
		}
		if model.big?.board.way?.isTogether != true {
			writeOut()
		} else if !all.contains(where: { $0.lifted == nil }) {
			// The keys that had lifted waited for this one: they would else be part of the next letter.
			(fingers, order) = ([:], [])
		}
		left()
		view.setNeedsDisplay()
		return true
	}

	/// Lets go of the lines of a letter once it is read.
	func dry() {
		guard !ink.isEmpty, model.big?.isInking != true else { return }
		ink = []
		view.setNeedsDisplay()
	}
}
