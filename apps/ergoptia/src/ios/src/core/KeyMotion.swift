// apps/ergoptia/src/ios/src/core/KeyMotion.swift

/// The short movement of a key that was just struck, off until the user asks for one.
public struct KeyMotion: Sendable {
	public enum Kind: String, CaseIterable, Sendable {
		case none, fade, pop, wave
	}

	/// How long a key moves once its finger has left, in seconds.
	static let lasts = Double(Tuning.Motion.lastsMs) / 1000
	/// Keys that may move at once: more fingers than that lift within the time of one.
	private static let most = Tuning.Motion.most
	/// How much smaller a key becomes, how strong its color stays, and how far its wave goes, in points.
	private static let smaller = Tuning.Motion.smaller
	private static let strong = Tuning.Motion.strong
	public static let far = Double(Tuning.Motion.far)
	private static let line = Double(Tuning.Motion.line)

	/// A key that moves, by its place on the board.
	private struct Struck {
		let x, y: Float
		let since: Double
	}

	/// What to draw of a key that moves: its size, how much of the color of a pressed key covers it, and a line around it.
	public struct Look: Equatable, Sendable {
		public var size = 1.0
		public var cover = 0.0
		/// How far the line stands from the key, how wide and how strong it is.
		public var wave: (distance: Double, width: Double, force: Double)?

		public static func == (a: Look, b: Look) -> Bool {
			a.size == b.size && a.cover == b.cover && a.wave?.distance == b.wave?.distance && a.wave?.force == b.wave?.force
		}
	}

	public let kind: Kind
	private var struck: [Struck] = []

	public init(_ kind: Kind) { self.kind = kind }

	/// The finger of a key left it.
	/// - Parameter isCalm: Whether nothing may move for pleasure alone.
	public mutating func left(_ key: Key, at now: Double, isCalm: Bool) {
		if kind == .none || isCalm { return }
		struck = (struck.filter { now - $0.since < KeyMotion.lasts } + [.init(x: key.x, y: key.y, since: now)]).suffix(KeyMotion.most)
	}

	/// Whether a key still moves: the next picture is then drawn too.
	public func moves(_ now: Double) -> Bool { struck.contains { now - $0.since < KeyMotion.lasts } }

	/// Whether this key is among those that moved, for the picture where it is at rest again.
	public func has(_ key: Key) -> Bool { struck.contains { $0.x == key.x && $0.y == key.y } }

	/// Forgets the keys at rest.
	public mutating func rest(_ now: Double) { struck.removeAll { now - $0.since >= KeyMotion.lasts } }

	/// How to draw a key now, or nil for one at rest: strongest when its finger leaves, and slower at the end.
	public func look(_ key: Key, at now: Double) -> Look? {
		let left = struck.filter { $0.x == key.x && $0.y == key.y }.map { 1 - (now - $0.since) / KeyMotion.lasts }.max() ?? 0
		guard left > 0 else { return nil }
		let force = min(1, left * left)
		var look = Look()
		switch kind {
		case .none: return nil
		case .fade: look.cover = KeyMotion.strong * force
		case .pop: look.size = 1 - KeyMotion.smaller * force
		case .wave: look.wave = (KeyMotion.far * (1 - force), KeyMotion.line * force, force)
		}
		return look
	}
}
