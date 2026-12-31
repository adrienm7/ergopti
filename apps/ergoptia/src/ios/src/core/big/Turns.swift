// apps/ergoptia/src/ios/src/core/big/Turns.swift

/// Where the thumb goes when it means a side of a big key: hardly anyone slides straight up or straight to the left. The
/// mean of the angles turns each side little by little. Eight numbers and their counts, on this phone alone (Turns.java).
public struct Turns: Sendable {
	/// So many slides weigh as much as the straight side one starts with.
	private static let doubt = Double(Tuning.Turns.doubt)
	/// Older slides fade once there are this many.
	private static let memory = Tuning.Turns.memory
	/// A side never turns more, in eighths of a turn: 18°.
	private static let most = Tuning.Turns.most
	private static let scale = Double(Tuning.Turns.scale)

	private struct Side {
		var mean = 0.0
		var count = 0
	}

	private var sides = [Side](repeating: Side(), count: Stroke.sides)
	/// The last slide, learned once another letter follows it: one that is erased was a mistake.
	private var last: (side: Int, away: Double)?
	/// Whether it learned something since it was read.
	public private(set) var isChanged = false

	/// - Parameter saved: What `saved` gave the last time; what is malformed teaches nothing.
	public init(_ saved: String? = nil) {
		let read = (saved ?? "").split(separator: ";").map { $0.split(separator: " ").compactMap { Int($0) } }
		guard read.count == Stroke.sides, read.allSatisfy({ $0.count == 2 && $0[1] >= 0 }) else { return }
		sides = read.map { Side(mean: Double($0[0]) / Turns.scale, count: min($0[1], Turns.memory)) }
	}

	/// The mean and the count of each side, as Android writes them.
	public var saved: String {
		sides.map { "\(Int(($0.mean * Turns.scale).rounded())) \($0.count);" }.joined()
	}

	/// How far this side is from where it is drawn, in eighths of a turn, clockwise.
	func of(_ side: Int) -> Double {
		let known = sides[side]
		let count = Double(known.count)
		return max(-Turns.most, min(Turns.most, known.mean * count / (count + Turns.doubt)))
	}

	/// A slide was read as this side, this far from where it is drawn.
	mutating func slid(_ side: Int, away: Double) {
		settle()
		// So far aside, it only got the letter because no other was there.
		if abs(away) <= 1 { last = (side, away) }
	}

	/// What was written stays: the last slide was right.
	mutating func settle() {
		guard let (side, away) = last else { return }
		let count = min(Turns.memory, sides[side].count + 1)
		sides[side].mean += (away - sides[side].mean) / Double(count)
		sides[side].count = count
		isChanged = true
		last = nil
	}

	/// The last letter was erased.
	mutating func drop() { last = nil }
}
