// apps/ergoptia/src/ios/src/core/Steady.swift

/// Which touches count for a hand that shakes: not the second one of a key that comes too soon, nor one too short.
public struct Steady: Sendable {
	/// How long a key ignores the next touch, and how long a finger must stay, in seconds; 0 for neither.
	private let gap, least: Double
	private var last: String?
	private var at = 0.0

	/// - Parameters: Both in milliseconds, as the settings keep them.
	public init(gap: Int, least: Int) { (self.gap, self.least) = (Double(gap) / 1000, Double(least) / 1000) }

	/// Whether each touch is judged by how long it stays: none is then taken for another's.
	public var isSlow: Bool { least > 0 }

	/// Whether a finger that lands on this key counts. One that does not starts the wait again: a tremor is many touches.
	public mutating func lands(_ key: String, at now: Double) -> Bool {
		if gap == 0 || key != last || now - at >= gap { return true }
		at = now
		return false
	}

	/// The finger left this key.
	/// - Returns: Whether it stayed long enough to write.
	public mutating func lifts(_ key: String, at now: Double, after stayed: Double) -> Bool {
		(last, at) = (key, now)
		return stayed >= least
	}
}
