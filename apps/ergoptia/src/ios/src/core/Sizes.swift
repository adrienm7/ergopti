// apps/ergoptia/src/ios/src/core/Sizes.swift

/// Where the keyboard stands: across the screen, or at one side for one hand. A narrow and a wide screen each remember
/// their own. The floating keyboard of an iPad is that of iOS, which then gives a narrow width.
public struct Stand: Equatable, Sendable {
	public enum Side: String, CaseIterable, Sendable {
		case full, left, right
	}

	/// What stays beside a keyboard for one hand: its buttons, wide enough for a finger.
	public static let beside = 56.0

	/// The setting of its side.
	public let id: String
	public let side: Side
	private let width: Double

	/// - Parameter screen: How wide the screen is.
	public init(_ settings: Settings, screen: Double) {
		let screen = (screen >= KeyboardModel.wide ? Mode.split : .narrow).rawValue
		id = "stand" + screen
		side = settings.choice(id)
		width = Double(settings.number("standWidth" + screen))
	}

	/// Where the keyboard stands across a screen, its margins included: what is beside it is for its buttons.
	public func panel(in screen: Double) -> (left: Double, width: Double) {
		if side == .full { return (0, screen) }
		let width = max(0, min(screen - Stand.beside, width))
		return (side == .left ? 0 : screen - width, width)
	}
}

/// The sizes of the keyboard on one screen: those of its mode, and those of a screen on its side or of an iPad once the
/// user set them apart. A length is in points. The rules are those of the Android keyboard, whose settings have the same names.
public struct Sizes: Equatable, Sendable {
	/// Where the keys stand when they do not take the whole width.
	private enum Hand: Int {
		case center, left, right
	}

	/// The settings that give a screen on its side and an iPad sizes of their own, and what ends the names of these.
	private static let lying = (apart: "sizesApart", end: "_flat")
	private static let unfolded = (apart: "openApart", end: "_open")
	/// The sizes of each mode; the others are those of every mode.
	private static let ofMode = ["height", "width", "hand", "side", "below"]

	public let keyHeight, padHeight, barHeight: Double
	/// Whether the bar stands over the keys: a page over them keeps it, which leads back to the letters.
	public let hasBar: Bool
	/// The space between two keys, between two rows, and what is left under the last one.
	public let space, lines, below: Double
	/// The size of the letters, 1 being the usual one.
	public let text, padText: Double
	/// What stays free at both sides of the keys between the hands, beside the space around every key.
	public let apart: Double
	private let side, width, padWidth: Double
	/// How much higher or lower than usual the user made the keys.
	private let tall: Double
	private let hand, padHand: Hand

	/// - Parameter screen: The size of the whole screen, as it is held.
	public init(_ settings: Settings, _ mode: Mode, screen: Screen) {
		self.init(settings, mode, isLying: screen.isLying, isUnfolded: screen.isUnfolded)
	}

	/// - Parameters:
	///   - isLying: Whether the screen is on its side.
	///   - isUnfolded: Whether it is wide whichever way it is held, as that of an iPad or of an open foldable.
	init(_ settings: Settings, _ mode: Mode, isLying: Bool, isUnfolded: Bool = false) {
		// What an iPad has not chosen is that of the screen on its side, then the usual one.
		let ends = [(isUnfolded, Sizes.unfolded), (isLying, Sizes.lying)].filter { $0.0 && settings.flag($0.1.apart) }.map(\.1.end)
		func number(_ id: String) -> Double {
			let name = Sizes.ofMode.contains(id) ? mode.rawValue : id == "apart" ? Mode.split.rawValue : ""
			let end = id == "hand" ? nil : ends.first { settings.isChosen(id + $0 + name) }
			return Double(settings.number(id + (end ?? "") + name))
		}
		(keyHeight, barHeight, below) = (number("height"), number("barHeight"), number("below"))
		hasBar = settings.flag("bar")
		tall = keyHeight / Double(settings.usual("height" + mode.rawValue))
		(space, lines, side) = (number("space"), number("lines"), number("side"))
		(text, width) = (number("text") / 100, number("width") / 100)
		apart = max(0, number("apart") - space)
		// The catalogue has no other place: settings refuse a value it does not list.
		hand = Hand(rawValue: Int(number("hand")))!
		(padHeight, padText) = (Double(settings.number("padHeight")), Double(settings.number("padText")) / 100)
		padWidth = mode.isWide ? Double(settings.number("padWidth")) / 100 : 1
		padHand = ["center": .center, "left": .left, "right": .right][settings.text("padPlace")]!
	}

	/// The size of the letter of a key: larger when iOS is asked for larger texts, as far as the key holds it.
	/// - Parameters:
	///   - most: What it never passes at the usual size, however tall the key.
	///   - grown: How much larger than usual iOS writes.
	public static func letter(height: Double, most: Double, scale: Double, grown: Double) -> Double {
		let usual = min(height * Tuning.Access.letter, most) * scale
		return max(usual, min(usual * grown, height * Tuning.Access.largest))
	}

	/// The height of a row of big keys, which follows that of the usual keys.
	public func rowHeight(of board: BigBoard) -> Double { Double(board.row) * tall }

	/// Whether the keys stand at the left, under the left hand.
	public var isLeft: Bool { hand == .left }

	/// Where the first key begins in the keyboard and how wide they all are, the space around each of them included.
	/// - Parameter isPad: Whether these are the keys of a field of numbers, which have a place of their own.
	public func keys(in panel: Double, isPad: Bool) -> (left: Double, width: Double) {
		// Half the space between two keys already lies around each of them.
		let margin = max(0, side - space / 2)
		let room = max(0, panel - 2 * margin)
		let width = room * (isPad ? padWidth : self.width)
		let free = room - width
		switch isPad ? padHand : hand {
		case .center: return (margin + free / 2, width)
		case .left: return (margin, width)
		case .right: return (margin + free, width)
		}
	}
}
