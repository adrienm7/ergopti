// apps/ergoptia/src/ios/src/core/Walk.swift

/// Tells whether the user walks, from the rhythm of the shakes of the phone, to aim wider meanwhile (Walk.java). Off at
/// first: on made-up touches it brought little. Nothing is kept beyond the last steps.
public struct Walk: Sendable {
	/// What the Earth pulls, which iOS counts as 1, in m/s².
	public static let earth = Tuning.Walk.earth
	/// How often the sensor is read, in seconds.
	public static let period = Tuning.Walk.period
	/// How far a likely letter reaches while walking, as the help to aim counts it: what the measure found best.
	static let reach = Tuning.Walk.reach
	/// A step shakes the phone by more than this, in m/s², and comes this long after the one before, in seconds.
	private static let shake = Tuning.Walk.shake
	private static let (soonest, latest) = (0.3, 1.0)
	/// So many steps in a row are a walk: less is a phone put down or taken.
	private static let steps = Tuning.Walk.steps
	/// How fast the usual pull, that of the Earth, follows what is felt.
	private static let follows = Tuning.Walk.follows

	private var usual: Double?
	private var isAbove = false
	private var steps = 0
	private var last = -Double.infinity

	public init() {}

	/// The phone is pulled this strongly, in m/s², at a time in seconds.
	public mutating func felt(_ pull: Double, at now: Double) {
		let before = usual ?? pull
		let after = before + (pull - before) * Walk.follows
		usual = after
		let isStrong = pull - after > Walk.shake
		if isStrong, !isAbove, now - last >= Walk.soonest {
			steps = now - last <= Walk.latest ? steps + 1 : 1
			last = now
		}
		isAbove = isStrong
	}

	/// The help to aim for this moment; none stays none.
	func reach(_ usual: Int, at now: Double) -> Int {
		usual > 0 && steps >= Walk.steps && now - last <= Walk.latest ? max(usual, Walk.reach) : usual
	}
}
