// apps/ergoptia/src/ios/src/core/Resizing.swift

import Foundation

/// A handle over the keys, and what it sizes.
public enum Handle: String, CaseIterable, Sendable {
	case top, left, right, bottom

	private var at: Int { ModeData.Handles.id.firstIndex(of: rawValue)! }
	public var name: String { ModeData.Handles.name[at] }
	/// How far one press of − or + goes.
	var step: Double { ModeData.Handles.step[at] }
	/// Whether it moves up and down.
	public var isFlat: Bool { self == .top || self == .bottom }
}

/// The sizes of a keyboard on the whole width while its handles are held: what each handle makes of them, inside the
/// limits of their settings.
struct Sizing: Equatable {
	private enum Hand {
		static let (center, left, right) = (0, 1, 2)
	}

	/// The settings of the same names: a height, a share of the width in percent, a place, two margins.
	var height, width, hand, side, below: Int

	/// The sizes once a handle went `by` away from the middle of the keyboard, or once that much was added below it.
	/// - Parameters:
	///   - rows: How many rows of keys share the height.
	///   - room: The width the keyboard may take, its margins included.
	func dragged(_ handle: Handle, by: Double, rows: Double, room: Double, _ settings: Settings) -> Sizing {
		func limited(_ id: String, _ value: Double) -> Int { settings.limited(id + Mode.narrow.rawValue, value) }
		var new = self
		if handle == .top {
			new.height = limited("height", Double(height) + by / rows)
			return new
		}
		if handle == .bottom {
			new.below = limited("below", Double(below) + by)
			return new
		}
		let margins = Double(side)
		let free = (room - 2 * margins) * Double(100 - width) / 100
		var left = margins + (hand == Hand.left ? 0 : hand == Hand.right ? free : free / 2)
		var right = margins + (hand == Hand.right ? 0 : hand == Hand.left ? free : free / 2)
		if handle == .left { left = max(0, left - by) } else { right = max(0, right - by) }
		let margin = limited("side", min(left, right))
		new.side = margin
		if min(left, right) > Double(margin) + 0.5 {
			// Wider gaps than a margin can be: only a keyboard in the middle has two, and the other edge follows the finger.
			if handle == .left { right = left } else { left = right }
			new.side = side
		}
		let inner = room - 2 * Double(new.side)
		new.width = limited("width", 100 * (inner - (left + right - 2 * Double(new.side))) / inner)
		new.hand = new.width == 100 || left == right ? Hand.center : left < right ? Hand.left : Hand.right
		return new
	}

	/// The width of a keyboard for one hand, or of a small one, once its edge went `by` away, `most` being free.
	static func across(_ width: Double, by: Double, most: Double) -> Int {
		Settings.within(min(width + by, most), Double(ModeData.Sizes.least), Double(ModeData.Sizes.most))
	}

	/// The keys of a small keyboard, in percent of the usual ones, once its top went `by` up, `usual` being their height.
	static func keys(_ percent: Double, by: Double, usual: Double) -> Int {
		Settings.within(percent + 100 * by / usual, Double(ModeData.Sizes.keysLeast), Double(ModeData.Sizes.keysMost))
	}
}

/// The sizes of the keyboard while its handles are shown: what they were, what is tried, and what is kept once the user is
/// done. The keys follow without a write, so that « Annuler » has nothing to undo.
public struct Resizing {
	/// What the keys on the screen tell of themselves, in points.
	public struct Room {
		/// How many rows share the height, and the most the screen leaves to a key.
		let rows, tallest: Double
		/// The width the keyboard may take, its margins included.
		let width: Double

		public init(rows: Double, tallest: Double, width: Double) { (self.rows, self.tallest, self.width) = (rows, tallest, width) }
	}

	private let settings: Settings
	public let stand: Stand
	private let mode: Mode
	/// The switch that gives this screen sizes of its own, and what ends their names; nil upright.
	private let own: Sizes.Own?
	private let first, usual: Sizing
	/// The sizes tried: those of a keyboard on the whole width, then the width and the keys of a narrower one.
	private var sizes: Sizing
	private var across, keys: Int
	/// The same when the finger came.
	private var from: (sizes: Sizing, across: Int, keys: Int)

	/// - Parameters:
	///   - mode: The way the keyboard is shown, which says whose sizes these are.
	///   - screen: The whole screen, as it is held.
	public init(_ settings: Settings, _ stand: Stand, _ mode: Mode, screen: Screen) {
		(self.settings, self.stand, self.mode) = (settings, stand, mode)
		own = Sizes.own(screen)
		func number(_ id: String, _ ends: [String]) -> Int { settings.number(Sizes.name(id, settings, mode, ends)) }
		func sizing(_ number: (String) -> Int) -> Sizing {
			Sizing(height: number("height"), width: number("width"), hand: number("hand"), side: number("side"), below: number("below"))
		}
		first = sizing { number($0, Sizes.ends(settings, screen)) }
		// Those a screen has until the user chooses: on its side or unfolded, those of the screen it follows.
		usual = own != nil
			? sizing { number($0, []) }
			: sizing { $0 == "side" ? settings.number("space") : settings.usual($0 + mode.rawValue) }
		sizes = first
		across = stand.mode == .float ? stand.floatWidth : stand.sideWidth
		keys = stand.floatKeys
		from = (first, across, keys)
	}

	/// A finger comes on a handle: what it does counts from here.
	public mutating func hold() { from = (sizes, across, keys) }

	/// The handle is this far from where it was held, in points: away from the middle, or up for the one below.
	public mutating func drag(_ handle: Handle, by: Double, in room: Room) {
		if handle == .top, stand.mode == .float {
			keys = Sizing.keys(Double(from.keys), by: by, usual: room.rows * Double(sizes.height))
		} else if !stand.mode.isAcross, !handle.isFlat {
			across = Sizing.across(Double(from.across), by: by, most: stand.most(in: room.width))
		} else {
			sizes = from.sizes.dragged(handle, by: by, rows: room.rows, room: room.width, settings)
			// Past what the screen has room for the keys would stop, and the finger go on alone.
			if handle == .top, Double(sizes.height) > room.tallest {
				sizes.height = settings.limited("height" + mode.rawValue, room.tallest.rounded(.down))
			}
		}
	}

	/// One press of − or +, without a finger that slides.
	public mutating func step(_ handle: Handle, isMore: Bool, in room: Room) {
		hold()
		drag(handle, by: (isMore ? 1 : -1) * handle.step * (handle == .top ? room.rows : 1), in: room)
	}

	/// What a handle sizes now, as the settings write it.
	public func value(_ handle: Handle) -> String {
		switch handle {
		case .bottom: return "\(sizes.below)"
		case .top: return stand.mode == .float ? "\(keys) %" : "\(sizes.height)"
		case .left, .right: return stand.mode.isAcross ? "\(sizes.width) %" : "\(across)"
		}
	}

	/// The sizes of the first day.
	public mutating func reset() {
		sizes = usual
		across = settings.usual(stand.id(stand.mode == .float ? .floatWidth : .sideWidth))
		if stand.posture.isWide { across = stand.mode == .float ? ModeData.Sizes.floatWide : ModeData.Sizes.sideWide }
		keys = ModeData.Sizes.keysUsual
	}

	/// What to keep, for this way to hold the screen and no other. Nil forgets a choice, which then follows again.
	public var changes: [(id: String, value: SettingsCatalog.Value?)] {
		var all: [(String, SettingsCatalog.Value?)] = []
		if sizes != first {
			let end = own?.end ?? ""
			if let own, !settings.flag(own.apart) {
				// Sizes of a time when this screen had its own would come back with the switch.
				let names = Sizes.ofMode.map { $0 + end + mode.rawValue } + Sizes.ofAll.map { $0 + end }
				for name in names where settings.isChosen(name) { all.append((name, nil)) }
				all.append((own.apart, .flag(true)))
			}
			for (name, path) in zip(Sizes.ofMode, [\Sizing.height, \.width, \.hand, \.side, \.below]) where sizes[keyPath: path] != first[keyPath: path] {
				let now = sizes[keyPath: path]
				all.append((name + end + mode.rawValue, now == usual[keyPath: path] ? nil : .number(now)))
			}
		}
		let isFloat = stand.mode == .float
		if across != (isFloat ? stand.floatWidth : stand.sideWidth) {
			all.append((stand.id(isFloat ? .floatWidth : .sideWidth), .number(across)))
		}
		if keys != stand.floatKeys { all.append((stand.id(.floatKeys), .number(keys))) }
		return all
	}

	/// The settings with the sizes tried.
	public var tried: Settings {
		var all = settings
		for (id, value) in changes { all.write(value, to: id) }
		return all
	}
}
