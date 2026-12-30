// apps/ergoptia/src/ios/src/core/Gestures.swift

/// Where fingers go together.
public enum Move: String, CaseIterable, Sendable {
	case tap, left, right, up, down

	/// How far a finger goes for it to be a move, in points.
	static let far = 26.0

	/// Where a finger went from where it fell, or nil while it is too near.
	public init?(dx: Double, dy: Double) {
		guard max(abs(dx), abs(dy)) >= Move.far else { return nil }
		self = abs(dx) > abs(dy) ? (dx < 0 ? .left : .right) : dy < 0 ? .up : .down
	}
}

/// Fingers that fall together on the keys: a gesture, or a very fast typing, which only their next moves tell. The times
/// and the rules are those of the Android keyboard.
public struct FingerGroup<Finger: Hashable> {
	public enum Outcome: Equatable {
		/// Nothing is known yet.
		case waits
		case gesture(Move)
		/// It was typing: every key is written, in the order the fingers fell.
		case types([Finger])
	}

	/// The most fingers of a gesture.
	private static var most: Int { 3 }
	/// The longest time between the first finger and the last, then of a tap, then between the first and the last to leave.
	private static var together: Double { 0.07 }
	private static var tap: Double { 0.26 }
	private static var lift: Double { 0.08 }

	private struct Place {
		let finger: Finger
		let x, y, at: Double
		var move: Move?
		var end: Double?
	}

	private var places: [Place] = []

	public init() {}

	public var isEmpty: Bool { places.isEmpty }
	public var count: Int { places.count }
	public func contains(_ finger: Finger) -> Bool { places.contains { $0.finger == finger } }

	/// Adds a finger that falls with the one before it.
	/// - Parameter first: The finger already down, with its place and its time, when the group is empty.
	/// - Returns: Whether they fell together.
	public mutating func join(
		_ finger: Finger, x: Double, y: Double, at: Double, first: (finger: Finger, x: Double, y: Double, at: Double)?
	) -> Bool {
		if isEmpty {
			guard let first, at - first.at <= Self.together else { return false }
			places = [Place(finger: first.finger, x: first.x, y: first.y, at: first.at)]
		} else if places.count >= Self.most || at - places[0].at > Self.together || places.contains(where: { $0.end != nil || $0.move != nil }) {
			return false
		}
		places.append(Place(finger: finger, x: x, y: y, at: at))
		return true
	}

	/// A finger went somewhere: once all of them went the same way, it is a gesture.
	public mutating func move(_ finger: Finger, x: Double, y: Double) -> Outcome {
		guard let i = places.firstIndex(where: { $0.finger == finger }) else { return .waits }
		places[i].move = Move(dx: x - places[i].x, dy: y - places[i].y)
		guard let move = places[i].move, places.allSatisfy({ $0.move == move }) else { return .waits }
		places = []
		return .gesture(move)
	}

	/// A finger left: once all of them did, a short touch is a tap, if a tap does something.
	public mutating func lift(_ finger: Finger, at: Double, hasTap: (Int) -> Bool) -> Outcome {
		guard let i = places.firstIndex(where: { $0.finger == finger }) else { return .waits }
		places[i].end = at
		let ends = places.compactMap(\.end)
		guard ends.count == places.count, let first = ends.min() else { return .waits }
		let group = places
		places = []
		let isTap = at - group[0].at < Self.tap && at - first < Self.lift && group.allSatisfy { $0.move == nil } && hasTap(group.count)
		return isTap ? .gesture(.tap) : .types(group.map(\.finger))
	}

	/// The system took the fingers away: nothing is written.
	public mutating func clear() { places = [] }
}
