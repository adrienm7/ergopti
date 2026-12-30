// apps/ergoptia/src/ios/src/core/big/Stroke.swift

import Foundation

/// What one finger did on a big key: a touch, a slide to one of eight sides, a slide out and back, or a circle. It keeps a
/// few sums and no trace, so that a finger that moves costs no memory. The rules are those of Stroke.java.
public struct Stroke: Sendable {
	public enum Kind: String, Sendable {
		case tap, slide, back, circle
	}

	/// The sides, clockwise from the top.
	static let sides = Tuning.Stroke.sides
	private static let side = 2 * Double.pi / Double(sides)
	/// A finger back within this share of its farthest point has returned.
	private static let back = Float(Tuning.Stroke.back)
	/// Three quarters of a turn are a circle: a slide out and back turns by a half.
	private static let round = 1.5 * Double.pi
	/// A bend sharper than this is where the finger comes back, not a part of a circle.
	private static let sharp = 0.6 * Double.pi
	/// The part of a slide that must be gone before its direction is read again, as a share of it.
	private static let step = Float(Tuning.Stroke.step)

	private let from: SIMD2<Float>
	private let least: Float
	private var now: SIMD2<Float>
	private var farthest = SIMD2<Float>()
	private var far: Float = 0
	private var last: SIMD2<Float>
	private var way: Double?
	private var turned = 0.0

	/// - Parameter least: How far a slide goes at least, in points.
	public init(x: Float, y: Float, least: Float) {
		from = SIMD2(x, y)
		(now, last) = (from, from)
		self.least = least
	}

	static func length(_ x: Float, _ y: Float) -> Double { hypot(Double(x), Double(y)) }

	/// The finger moved there.
	public mutating func to(x: Float, y: Float) {
		now = SIMD2(x, y)
		let gone = now - from
		let distance = Float(Stroke.length(gone.x, gone.y))
		if distance > far { (far, farthest) = (distance, gone) }
		let moved = now - last
		if Stroke.length(moved.x, moved.y) < Double(Stroke.step * least) { return }
		let direction = atan2(Double(moved.y), Double(moved.x))
		if let way {
			let bend = (direction - way).remainder(dividingBy: 2 * .pi)
			if abs(bend) < Stroke.sharp { turned += bend }
		}
		(way, last) = (direction, now)
	}

	/// Whether the finger went too far for a touch: it no longer waits for a long press.
	public var hasLeft: Bool { far >= least }

	public var kind: Kind {
		if !hasLeft { return .tap }
		if abs(turned) >= Stroke.round { return .circle }
		let gone = now - from
		return Stroke.length(gone.x, gone.y) < Double(Stroke.back * far) ? .back : .slide
	}

	/// Whether it writes a capital: a slide out and back, or a circle.
	var isCapital: Bool { kind == .back || kind == .circle }

	/// Whether it writes the letter of the key itself, not one of its sides.
	var staysOnKey: Bool { kind == .tap || kind == .circle }

	/// Where it goes, in turns of an eighth from the top; not whole, so that a side without a letter gives way to the next.
	var side: Double {
		let gone = kind == .back ? farthest : now - from
		let angle = atan2(Double(gone.x), Double(-gone.y)) / Stroke.side
		return angle < 0 ? angle + Double(Stroke.sides) : angle
	}
}
