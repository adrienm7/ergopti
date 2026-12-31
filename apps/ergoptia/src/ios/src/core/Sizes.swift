// apps/ergoptia/src/ios/src/core/Sizes.swift

/// The sizes of the keyboard on one screen: those of its mode, and those of a screen on its side or of an iPad once the
/// user set them apart. A length is in points. The rules are those of the Android keyboard, whose settings have the same names.
public struct Sizes: Equatable, Sendable {
	/// Where the keys stand when they do not take the whole width.
	private enum Hand: Int {
		case center, left, right
	}

	/// The settings that give a screen on its side and an iPad sizes of their own, and what ends the names of these.
	typealias Own = (apart: String, end: String)
	private static let lying: Own = ("sizesApart", "_flat")
	private static let unfolded: Own = ("openApart", "_open")
	/// The sizes of each mode, then those that a screen of its own has for every mode.
	static let ofMode = ["height", "width", "hand", "side", "below"]
	static let ofAll = ModeData.Apart.everyMode

	/// What gives a screen sizes of its own, or nil for a phone held upright.
	static func own(_ screen: Screen) -> Own? { screen.isUnfolded ? unfolded : screen.isLying ? lying : nil }

	/// What may end the names of the sizes of a screen, the first that is chosen being right: what an iPad has not chosen is
	/// that of the screen on its side, then the usual one.
	static func ends(_ settings: Settings, _ screen: Screen) -> [String] {
		ends(settings, isLying: screen.isLying, isUnfolded: screen.isUnfolded)
	}

	private static func ends(_ settings: Settings, isLying: Bool, isUnfolded: Bool) -> [String] {
		[(isUnfolded, unfolded), (isLying, lying)].filter { $0.0 && settings.flag($0.1.apart) }.map(\.1.end)
	}

	/// The setting that says a size.
	static func name(_ id: String, _ settings: Settings, _ mode: Mode, _ ends: [String]) -> String {
		let name = ofMode.contains(id) ? mode.rawValue : id == "apart" ? Mode.split.rawValue : ""
		return id + (ends.first { settings.isChosen(id + $0 + name) } ?? "") + name
	}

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

	/// - Parameters:
	///   - screen: The size of the whole screen, as it is held.
	///   - share: How high the keys are, 1 being as high as the settings say.
	public init(_ settings: Settings, _ mode: Mode, screen: Screen, share: Double = 1) {
		self.init(settings, mode, isLying: screen.isLying, isUnfolded: screen.isUnfolded, share: share)
	}

	/// - Parameters:
	///   - isLying: Whether the screen is on its side.
	///   - isUnfolded: Whether it is wide whichever way it is held, as that of an iPad or of an open foldable.
	init(_ settings: Settings, _ mode: Mode, isLying: Bool, isUnfolded: Bool = false, share: Double = 1) {
		let ends = Sizes.ends(settings, isLying: isLying, isUnfolded: isUnfolded)
		func number(_ id: String) -> Double { Double(settings.number(Sizes.name(id, settings, mode, ends))) }
		(keyHeight, barHeight, below) = (number("height") * share, number("barHeight"), number("below"))
		hasBar = settings.flag("bar")
		tall = keyHeight / Double(settings.usual("height" + mode.rawValue))
		(space, lines, side) = (number("space"), number("lines"), number("side"))
		(text, width) = (number("text") / 100, number("width") / 100)
		apart = max(0, number("apart") - space)
		// The catalogue has no other place: settings refuse a value it does not list.
		hand = Hand(rawValue: Int(number("hand")))!
		(padHeight, padText) = (Double(settings.number("padHeight")) * share, Double(settings.number("padText")) / 100)
		padWidth = mode.isWide ? Double(settings.number("padWidth")) / 100 : 1
		padHand = ["center": .center, "left": .left, "right": .right][settings.text("padPlace")]!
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
