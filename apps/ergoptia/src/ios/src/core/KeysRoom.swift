// apps/ergoptia/src/ios/src/core/KeysRoom.swift

import Foundation

#if canImport(CoreGraphics)
	// Apple keeps the rectangles there; on Linux, Foundation has them.
	import CoreGraphics
#endif

/// Where the keys stand in the room of the keyboard: their margins, and the side of a keyboard narrower than the screen.
public struct KeysRoom: Equatable, Sendable {
	/// Where a narrower keyboard stands, by the number the shared settings give it.
	enum Hand: Int {
		case center, left, right
	}

	/// Of the width between the margins.
	private let share: Double
	private let hand: Hand
	private let side: Double
	/// Under the keys.
	public let below: Double

	/// - Parameter isWhole: Whether the page takes the whole width whatever the settings, as that of the digits does.
	public init(_ settings: Settings, isWhole: Bool) {
		guard let hand = Hand(rawValue: settings.number("hand")) else {
			preconditionFailure("hand: unknown choice \(settings.number("hand"))")
		}
		self.hand = hand
		share = isWhole ? 1 : Double(settings.number("width")) / 100
		// Half the space between two keys already lies around each of them.
		side = max(0, Double(settings.number("side")) - Double(settings.number("space")) / 2)
		below = Double(settings.number("below"))
	}

	/// The place of the keys, each with half the space around it.
	public func frame(width: Double, height: Double) -> CGRect {
		let all = max(0, width - 2 * side)
		let free = all * (1 - share)
		let shift: Double
		switch hand {
		case .center: shift = free / 2
		case .left: shift = 0
		case .right: shift = free
		}
		return CGRect(x: side + shift, y: 0, width: all - free, height: max(0, height - below))
	}
}
