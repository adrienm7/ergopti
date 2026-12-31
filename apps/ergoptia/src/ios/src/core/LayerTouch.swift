// apps/ergoptia/src/ios/src/core/LayerTouch.swift

/// The layer under the fingers: opened by a key that stays pressed (the space bar), or kept open by pressing that key
/// twice. LayerHold tells a layer from two thumbs in a hurry; this one knows which key does what meanwhile
/// (LayerTouch.java). Times are in ms.
public struct LayerTouch<Finger: Hashable> {
	/// The layers a key opens, as its setting names them.
	public enum Layer: String, CaseIterable {
		case none
		case navigation = "nav"
		case signs
	}

	/// What the keyboard does, in the order given.
	public enum Step: Equatable {
		/// A layer opened or closed: other signs on the keys.
		case shows
		/// The key that was held writes what a tap on it writes.
		case taps(Finger)
		/// A finger the layer had taken writes its letter.
		case types(Finger)
		/// Does what a key of the layer says; nil for one it leaves empty.
		case plays(HeldLayer.Deed?, Finger)
		/// Does the usual work of a key the layer leaves alone, such as Backspace.
		case presses(Finger)
	}

	public private(set) var open = Layer.none
	public private(set) var isLocked = false

	private var hold: LayerHold<Finger>?
	private var holder: Finger?
	private var opener: String?
	private var opens = Layer.none
	private var taken: [Finger: Key] = [:]
	private var hasActed = false
	/// When this key was last tapped, to tell the second press.
	private var tapped: Int?
	private var isMirrored = false
	private var twins: (board: Int, places: [String: String])?

	public init() {}

	/// The place of a key, as the layers name it; nil for one that has none.
	static func place(_ key: Key) -> String? {
		switch key.kind {
		case .space: return "Space"
		case .tab: return "Tab"
		case .caps: return "CapsLock"
		case .alt: return "AltRight"
		case .character: return key.code
		// The digits of a keyboard that has no row of them in its layout.
		case .text: return key.text.flatMap { Int($0) != nil && $0.count == 1 ? "Digit" + $0 : nil }
		default: return nil
		}
	}

	/// The setting of a key that opens a layer while it is held.
	static func setting(_ place: String) -> String { "layerKey_" + place }

	/// The layer a key opens while it is held.
	static func opens(_ key: Key, _ settings: Settings) -> Layer {
		guard let name = place(key).map(setting), settings.has(name) else { return .none }
		return settings.choice(name)
	}

	public var isNavigating: Bool { open == .navigation }
	public var isHeld: Bool { hold != nil }

	/// Whether this key keeps the layer open, or closes it.
	public func isOpener(_ key: Key) -> Bool { open != .none && LayerTouch.place(key) == opener }

	/// Whether the layer has this finger, or its key is the one that is held.
	public func has(_ finger: Finger) -> Bool { taken[finger] != nil || hold != nil && holder == finger }

	/// Whether the layer says something of this key, or leaves it empty; the others do their usual work.
	public func covers(_ key: Key, _ layer: HeldLayer) -> Bool {
		guard isNavigating, !isOpener(key), let place = LayerTouch.place(key) else { return false }
		return key.kind == .character || key.kind == .text || layer.deed(seen(place)) != nil
	}

	/// What a key does on the open layer; nil for one the layer leaves free.
	public func deed(_ key: Key, _ layer: HeldLayer) -> HeldLayer.Deed? {
		guard isNavigating, let place = LayerTouch.place(key) else { return nil }
		return layer.deed(seen(place))
	}

	private func seen(_ place: String) -> String { isMirrored ? twins?.places[place] ?? place : place }

	/// The keys on the screen, for a layer as in a mirror: each takes what the one at the same distance of the other edge
	/// does, in the same row.
	public mutating func follow(_ board: Board, version: Int) {
		guard twins?.board != version else { return }
		var places: [String: String] = [:]
		let keys = board.keys.filter { $0.kind == .character && $0.code != nil }
		for key in keys {
			let at = board.width - key.x - key.width / 2
			let row = keys.filter { $0.y == key.y }
			func distance(_ other: Key) -> Float { abs(other.x + other.width / 2 - at) }
			guard let twin = row.min(by: { distance($0) < distance($1) }), distance(twin) < key.width else { continue }
			places[key.code!] = twin.code
		}
		twins = (version, places)
	}

	// ======= Fingers =======

	/// When `pass` must be called next if nothing happens before, or nil.
	public var next: Int? { hold?.next }

	/// A finger lands on a key, alone.
	/// - Returns: Whether the key opens a layer when it stays.
	public mutating func begin(_ finger: Finger, _ key: Key, _ settings: Settings, _ now: Int) -> Bool {
		let layer = LayerTouch.opens(key, settings)
		guard layer != .none else { return false }
		let place = LayerTouch.place(key)
		if opener != place { tapped = nil }
		(opener, opens, holder, hasActed) = (place, layer, finger, false)
		isMirrored = settings.flag("layerMirror")
		hold = LayerHold(at: now, delay: settings.number("hold"), overlap: Tuning.LayerHold.overlap)
		isLocked = tapped.map { now - $0 < Tuning.LayerHold.twiceMs } ?? false
		return true
	}

	/// Time passes.
	public mutating func pass(_ now: Int, _ layer: HeldLayer) -> [Step] {
		let steps = hold?.pass(now) ?? []
		return does(steps, now, layer)
	}

	/// The held key slides.
	/// - Returns: What to do, and whether the slide still moves the cursor: not once the layer served.
	public mutating func slide(_ now: Int, _ layer: HeldLayer) -> (steps: [Step], moves: Bool) {
		guard hold != nil, !hasActed else { return ([], false) }
		let steps = hold?.slide(now) ?? []
		return (does(steps, now, layer), true)
	}

	/// Another finger lands.
	/// - Returns: What to do, and whether the layer takes this finger.
	public mutating func land(_ finger: Finger, _ key: Key, _ now: Int, _ layer: HeldLayer) -> (steps: [Step], isTaken: Bool) {
		guard hold != nil else {
			if open == .none { return ([], false) }
			if isOpener(key) { return (close(), true) }
			taken[finger] = key
			return (does([.acts(finger)], now, layer), true)
		}
		taken[finger] = key
		guard let (steps, isTaken) = hold?.land(finger, now) else { return ([], false) }
		let done = does(steps, now, layer)
		if !isTaken { forget() }
		return (done, isTaken)
	}

	/// A finger of the layer lifts, or the one of the key that is held.
	public mutating func lift(_ finger: Finger, _ now: Int, _ layer: HeldLayer) -> [Step] {
		if hold != nil, holder == finger {
			let steps = hold?.end(now) ?? []
			let done = does(steps, now, layer)
			forget()
			return done
		}
		let steps = hold?.lift(finger, now) ?? []
		let done = does(steps, now, layer)
		taken[finger] = nil
		return done
	}

	/// The key that is held turned out to do something else, as a gesture of several fingers.
	public mutating func forget() { (hold, taken) = (nil, [:]) }

	/// Leaves the layer at once.
	public mutating func stop() -> [Step] {
		forget()
		tapped = nil
		return close()
	}

	private mutating func close() -> [Step] {
		isLocked = false
		if open == .none { return [] }
		open = .none
		return [.shows]
	}

	private mutating func does(_ steps: [LayerHold<Finger>.Step], _ now: Int, _ layer: HeldLayer) -> [Step] {
		steps.flatMap { step -> [Step] in
			switch step {
			case .opens:
				open = opens
				return [.shows]
			case .acts(let finger):
				hasActed = true
				// The key of the signs leaves the layer: it would show nothing of its own under it.
				if taken[finger]?.kind == .page { return close() + [.presses(finger)] }
				guard let key = taken[finger], covers(key, layer) else { return [.presses(finger)] }
				return [.plays(deed(key, layer), finger)]
			// Pressed twice, the layer stays after the finger.
			case .closes: return isLocked ? [] : close()
			case .taps:
				// The second press keeps the layer: it writes nothing more.
				if isLocked, open != .none { return [] }
				isLocked = false
				tapped = now
				return holder.map { [.taps($0)] } ?? []
			case .types(let finger): return isLocked ? [] : [.types(finger)]
			}
		}
	}
}

/// Plays what the keys of a layer say, with the count that multiplies the next one (Deeds.java).
public struct Deeds {
	/// How many times the next one that repeats runs; 1 is once, as usual.
	public private(set) var times = 1

	public init() {}

	/// Forgets the count: a layer opens.
	public mutating func forget() { times = 1 }

	/// The actions to do for a key.
	/// - Parameter isAgain: For a key that is held and comes once more.
	public mutating func play(_ deed: HeldLayer.Deed?, isAgain: Bool = false) -> [String] {
		switch deed {
		case nil, .refused, .act(KeyboardModel.nothing, _): return []
		case .count(let count):
			times = count
			return []
		case .act(let action, let repeats):
			if isAgain, !repeats { return [] }
			defer { times = 1 }
			return Array(repeating: action, count: repeats ? times : 1)
		}
	}
}
