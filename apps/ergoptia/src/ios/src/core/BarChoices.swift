// apps/ergoptia/src/ios/src/core/BarChoices.swift

/// What the user chose for the bar over the keys: its buttons, and how the offers look.
public struct BarChoices: Equatable, Sendable {
	/// How the key that writes an offer is drawn beside it.
	public enum TipKey: String, CaseIterable, Sendable {
		case key, part
		case lightPart = "light_part"
		case lightKey = "light_key"
		case light

		/// Whether the whole offer takes the color of that key.
		public var isLight: Bool { self != .key && self != .part }
		/// Whether the offer is cut in two, the key at its left.
		public var isPart: Bool { self == .part || self == .lightPart }
		/// Whether the sign stands on a small key of its own.
		public var isCap: Bool { self == .key || self == .lightKey }
	}

	/// The buttons from left to right, each with its setting: the numbers are those of Android.
	private static let tools: [(id: String, kind: KeyKind)] = [
		("tool8", .emoji), ("tool10", .stand), ("tool0", .undo), ("tool2", .copy), ("tool3", .paste), ("tool4", .clips),
		("tool5", .speak), ("tool7", .hands)
	]

	private let tools: [KeyKind]
	public let hasHide: Bool
	private let hasSettings: Bool
	/// Whether the button of the layouts, which says the one in use, begins the bar.
	public let hasName: Bool
	/// Whether the buttons at both ends stay beside the offers, instead of behind an arrow.
	public let stays: Bool
	/// Whether the button of the emojis stays beside the offers.
	public let keepsEmojis: Bool
	/// Whether an offer recalls the abbreviation it comes from.
	public let recalls: Bool
	/// Whether the offers share the width they leave.
	public let fills: Bool
	/// Whether an offer alone stands in the middle.
	public let centers: Bool
	public let tipKey: TipKey
	/// Whether the arrow that brings the buttons stays while a word is being written.
	public let keepsArrow: Bool
	/// What stands between two offers, and over them, in points.
	public let gap, over: Double

	public init(_ settings: Settings) {
		tools = BarChoices.tools.filter { settings.flag($0.id) }.map(\.kind)
		(hasHide, hasSettings, hasName) = (settings.flag("tool12"), settings.flag("barGear"), settings.flag("barName"))
		(stays, keepsEmojis) = (settings.flag("barStay"), settings.flag("emojiStays"))
		(recalls, fills) = (settings.flag("tipInput"), settings.flag("tipsFill"))
		keepsArrow = settings.flag("barMore")
		// As between two keys and two rows, unless the user chose another.
		func margin(_ id: String) -> Double { Double(settings.number(settings.flag("tipGapAsKeys") ? id : "tipGap")) }
		(gap, over) = (margin("space"), margin("lines"))
		(centers, tipKey) = (settings.text("tipPlace") == "center", settings.choice("tipKey"))
	}

	/// The buttons the bar shows while nothing is offered, but for the one that hides the keyboard.
	/// - Parameters:
	///   - isWide: Whether the screen may cut the keyboard in two.
	///   - hasEmojis: Whether a key leads to the emojis already.
	///   - needsGlobe: Whether iOS shows no key of its own to change the keyboard: Apple then requires one.
	public func buttons(isWide: Bool, hasEmojis: Bool, needsGlobe: Bool) -> [KeyKind] {
		(hasName ? [.layouts] : []) + tools.filter { ($0 != .hands || isWide) && ($0 != .emoji || !hasEmojis) }
			+ ends(needsGlobe: needsGlobe)
	}

	/// The buttons at the right of the bar, beside the one that hides the keyboard.
	public func ends(needsGlobe: Bool) -> [KeyKind] { (hasSettings ? [.settings] : []) + (needsGlobe ? [.globe] : []) }
}
