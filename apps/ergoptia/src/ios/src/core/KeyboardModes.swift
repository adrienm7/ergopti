// apps/ergoptia/src/ios/src/core/KeyboardModes.swift

import Foundation

/// How the screen is held, each way with its own mode: upright, on its side, or unfolded, which an iPad always is.
public enum Posture: String, CaseIterable, Sendable {
	case upright, lying, unfolded

	private var at: Int { ModeData.Postures.id.firstIndex(of: rawValue)! }
	/// What ends the names of its settings.
	public var end: String { ModeData.Postures.end[at] }
	/// How the pages of settings call it.
	public var title: String { ModeData.Postures.name[at] }
	/// What the settings say of it.
	public var help: String { ModeData.Postures.help[at] }
	/// The one whose choice it has until it has its own.
	var follows: Posture? { Posture(rawValue: ModeData.Postures.follows[at]) }
	public var isWide: Bool { self != .upright }

	/// - Parameters:
	///   - width: What the keyboard may take across the screen, in points.
	///   - least: The least side of the screen, which tells a phone on its side from an iPad.
	public init(width: Double, least: Double) {
		self = width < KeyboardModel.wide ? .upright : least < KeyboardModel.wide ? .lying : .unfolded
	}
}

/// Where the keyboard stands and how its keys share the width: the modes of the list both phones share (ModeData).
public enum KeyboardMode: String, CaseIterable, Sendable {
	case standard, left, right, thumbs, float

	/// The setting that holds it, before the end of a posture.
	public static let setting = "stand"
	/// What a version before the modes stored for the whole width, its halves as the old switch says.
	static let whole = "full"
	/// The part of the width that a narrow screen leaves free between the halves, in percent; 0 for the usual gap.
	private static let cut = "gapFold"

	private var at: Int { ModeData.Modes.id.firstIndex(of: rawValue)! }
	public var name: String { ModeData.Modes.name[at] }
	/// What can be sized in it.
	public var handles: [Handle] { ModeData.Modes.holds[at].map { Handle(rawValue: $0)! } }
	/// Whether the keyboard has the whole width, its two halves together or apart.
	public var isAcross: Bool { self == .standard || self == .thumbs }

	/// The keyboard drawn on a screen: its parts, each as left, top, width and height from 0 to 1.
	public func parts(isWide: Bool) -> [(left: Double, top: Double, width: Double, height: Double)] {
		(isWide ? ModeData.Modes.wide : ModeData.Modes.narrow)[at].map { part in
			let part = part.map { $0 / 100 }
			return (part[0], part[1], part[2], part[3])
		}
	}

	/// The mode of a posture. One that chose none has that of the posture it follows, unless both take the whole width.
	public init(_ settings: Settings, _ posture: Posture) {
		let isParted = posture.isWide ? settings.flag("split") : settings.number(KeyboardMode.cut) > 0
		self = isParted ? .thumbs : .standard
		var held: Posture? = posture
		while let now = held {
			let name = KeyboardMode.setting + now.end
			// Not what the setting follows: that depends on the posture asked for.
			let own = settings.isChosen(name) ? settings.text(name) : ""
			if own == KeyboardMode.whole { return }
			if let mode = KeyboardMode(rawValue: own) {
				if !mode.isAcross || now.isWide == posture.isWide { self = mode }
				return
			}
			held = now.follows
		}
	}

	/// The free columns between the halves of a narrow keyboard, or 0 when its keys would get too small.
	/// - Parameters:
	///   - width: What the keys share, in points.
	///   - columns: How many the board has when it is whole.
	static func gap(_ settings: Settings, width: Double, columns: Double) -> Double {
		gap(cut: settings.number(cut), width: width, columns: columns)
	}

	/// - Parameter cut: The part of the width the user leaves free, in percent, or 0 for the usual gap.
	static func gap(cut: Int, width: Double, columns: Double) -> Double {
		let most = width / Double(Tuning.Keyboard.keyLeast) - columns
		let wanted = cut > 0 ? columns * Double(cut) / Double(100 - cut) : ModeData.Thumbs.gap
		let least = Double(ModeData.Thumbs.least)
		return most < least ? 0 : max(least, min(most, wanted))
	}

	/// Whether keys that share this width are narrower than a finger hits well.
	public static func isSmall(width: Double, columns: Double) -> Bool { width < columns * Double(Tuning.Keyboard.keyLeast) }
}

/// Where the keyboard stands on the screen as it is held: across it, at one side for one hand, or smaller inside its area,
/// which is all iOS leaves to a keyboard that would float. Each posture remembers its own mode and widths; until the user
/// chooses there, it does as the posture it follows.
public struct Stand: Equatable, Sendable {
	/// What stays beside a keyboard for one hand: its buttons, wide enough for a finger.
	public static let beside = Double(ModeData.Sizes.beside)
	/// The least Apple asks for a target: what stays at each side of a small keyboard in the middle.
	public static let target = 44.0 // system-api: the least of a target in the guidelines of Apple
	/// The places of a small keyboard: at the left, in the middle, at the right.
	public static let places = [0, ModeData.Sizes.x, ModeData.Sizes.end]

	/// The settings, each ended as those of the posture.
	enum Name: String {
		case sideWidth = "standWidth"
		case floatWidth, floatKeys, floatX
	}

	public let posture: Posture
	public let mode: KeyboardMode
	/// The widths of a keyboard for one hand and of a small one, the height of the keys of the last in percent of the usual
	/// one, and its place.
	let sideWidth, floatWidth, floatKeys: Int
	public let floatX: Int

	public init(_ settings: Settings, _ posture: Posture) {
		(self.posture, mode) = (posture, KeyboardMode(settings, posture))
		func number(_ name: Name) -> Int { settings.number(name.rawValue + posture.end) }
		(sideWidth, floatWidth) = (number(.sideWidth), number(.floatWidth))
		(floatKeys, floatX) = (number(.floatKeys), number(.floatX))
	}

	/// The setting that holds its mode, and the one that holds the place of a small keyboard.
	public var modeId: String { KeyboardMode.setting + posture.end }
	public var placeId: String { id(.floatX) }
	func id(_ name: Name) -> String { name.rawValue + posture.end }

	/// How high its keys are, 1 being as high as the settings say.
	public var share: Double { mode == .float ? Double(floatKeys) / 100 : 1 }

	/// What the fingers learned is kept for each of these: the halves of a wide screen are a way to show the keys (`Mode`), and
	/// the name of the whole width is that of the first version.
	public var place: String { mode == .standard || (mode == .thumbs && posture.isWide) ? KeyboardMode.whole : mode.rawValue }

	/// The most a narrower keyboard takes of a screen: the rest is for its buttons.
	func most(in screen: Double) -> Double { max(0, screen - (mode == .float ? 2 * Stand.target : Stand.beside)) }

	/// Where the keyboard stands across a screen, its margins included: what is beside it is for its buttons.
	public func panel(in screen: Double) -> (left: Double, width: Double) {
		if mode.isAcross { return (0, screen) }
		let width = min(most(in: screen), Double(mode == .float ? floatWidth : sideWidth))
		let free = screen - width
		switch mode {
		case .left: return (0, width)
		case .right: return (free, width)
		default: return (free * Double(floatX) / Double(ModeData.Sizes.end), width)
		}
	}
}
