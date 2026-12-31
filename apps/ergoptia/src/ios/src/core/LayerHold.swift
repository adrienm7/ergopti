// apps/ergoptia/src/ios/src/core/LayerHold.swift

/// One key held to open a layer, such as the space bar for navigation, and the fingers that land meanwhile: is it a tap in
/// fast typing, or a layer? It is a layer once the key was held alone for its whole delay, or slid, and only for a finger
/// that then stays with it a moment: two thumbs that overlap never open it.
public struct LayerHold<Finger: Equatable> {
	/// What the keyboard does, in the order given.
	public enum Step: Equatable {
		case opens
		/// The other finger does what its key says on the layer.
		case acts(Finger)
		case closes
		/// The held key writes what a tap on it writes.
		case taps
		/// The other finger writes its letter.
		case types(Finger)
	}

	private struct Other {
		let finger: Finger
		let acts: Int
	}

	private let opensAt: Int
	private let overlap: Int
	private var others: [Other] = []
	public private(set) var isOpen = false
	private var isUsed = false
	private var isOver = false

	/// - Parameter delay: How long the key is held before its layer opens, in ms, as `overlap`.
	public init(at now: Int, delay: Int, overlap: Int) {
		(opensAt, self.overlap) = (now + delay, overlap)
	}

	/// When `pass` must be called next if nothing happens before, or nil.
	public var next: Int? {
		if isOver { return nil }
		return [isOpen || isUsed ? nil : opensAt, others.first?.acts].compactMap { $0 }.min()
	}

	/// Time passes.
	public mutating func pass(_ now: Int) -> [Step] {
		if isOver { return [] }
		var steps = !isOpen && !isUsed && now >= opensAt ? open() : []
		while let other = others.first, other.acts <= now { steps.append(act(others.removeFirst().finger)) }
		return steps
	}

	/// The key slides: it moves the cursor, so it is no tap any more, and only another finger opens the layer.
	public mutating func slide(_ now: Int) -> [Step] {
		let steps = pass(now)
		isUsed = true
		return steps
	}

	/// - Returns: What to do, and whether the layer takes this finger; otherwise it types as if no key was held.
	public mutating func land(_ finger: Finger, _ now: Int) -> (steps: [Step], isTaken: Bool) {
		var steps = pass(now)
		if isOver { return (steps, false) }
		if !isOpen && !isUsed {
			isOver = true
			return (steps + [.taps], false)
		}
		if !isOpen { steps += open() }
		// The one before is meant too: nobody rolls over three keys.
		while !others.isEmpty { steps.append(act(others.removeFirst().finger)) }
		if isUsed { steps.append(act(finger)) } else { others.append(Other(finger: finger, acts: now + overlap)) }
		return (steps, true)
	}

	/// Another finger lifts while the key is held: it was a press of its own.
	public mutating func lift(_ finger: Finger, _ now: Int) -> [Step] {
		let steps = pass(now)
		guard let at = others.firstIndex(where: { $0.finger == finger }) else { return steps }
		return steps + [act(others.remove(at: at).finger)]
	}

	/// The key is let go.
	public mutating func end(_ now: Int) -> [Step] {
		var steps = pass(now)
		if isOver { return steps }
		isOver = true
		if isOpen { steps.append(.closes) }
		if !isUsed { steps.append(.taps) }
		steps += others.map { .types($0.finger) }
		others = []
		return steps
	}

	private mutating func open() -> [Step] {
		isOpen = true
		return [.opens]
	}

	private mutating func act(_ finger: Finger) -> Step {
		isUsed = true
		return .acts(finger)
	}
}
