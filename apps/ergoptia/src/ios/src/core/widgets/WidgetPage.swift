// apps/ergoptia/src/ios/src/core/widgets/WidgetPage.swift

import Foundation

/// The places a widget may have, as iOS names them.
public enum WidgetSize: String, CaseIterable, Sendable {
	/// The three of the lock screen: a line beside the date, a circle and a rectangle.
	case inline, circle, bar
	/// Those of the home screen, the last one for iPad alone.
	case small, medium, large, extra

	/// The names of the shared data; « 4x1 » has no place on iOS.
	private static let shared: [String: WidgetSize] = ["1x1": .circle, "2x1": .bar, "2x2": .small, "4x2": .medium, "4x4": .large]

	/// The sizes a widget has. A number stands beside the date too, and what is large on a phone is larger on an iPad.
	public static func all(_ row: WidgetCatalog.Row) -> [WidgetSize] {
		let own = row.sizes.compactMap { shared[$0] }
		let line: [WidgetSize] = row.group == "typing" && !Set(own).isDisjoint(with: [.circle, .bar]) ? [.inline] : []
		return line + own + (own.contains(.large) ? [.extra] : [])
	}

	public var isOnLockScreen: Bool { [.inline, .circle, .bar].contains(self) }
}

/// What a touch does.
public enum WidgetLink: Equatable, Hashable, Sendable {
	/// Opens a page of the app: one of the settings, « stats », « note », « exercise », « hotstrings », « layouts »…
	case open(String)
	/// Copies a text.
	case copy(String)
	/// Changes the theme or the layout of the keyboard.
	case wear(String), type(String)

	private static let scheme = "widget"

	/// The address that iOS gives the app after a touch.
	public var address: String {
		let (verb, value): (String, String)
		switch self {
		case .open(let page): (verb, value) = ("open", page)
		case .copy(let text): (verb, value) = ("copy", text)
		case .wear(let theme): (verb, value) = ("wear", theme)
		case .type(let layout): (verb, value) = ("type", layout)
		}
		// Every byte is written: a text may hold any sign.
		return "\(WidgetLink.scheme)://\(verb)/" + value.utf8.map { byte in
			let hex = String(byte, radix: 16)
			return hex.count == 1 ? "0" + hex : hex
		}.joined()
	}

	/// - Parameter address: What `address` gave; nil for anything else.
	public init?(address: String) {
		let parts = address.split(separator: "/", omittingEmptySubsequences: false)
		guard parts.count == 4, parts[0] == "\(WidgetLink.scheme):", parts[3].count.isMultiple(of: 2) else { return nil }
		let digits = Array(parts[3])
		let bytes = stride(from: 0, to: digits.count, by: 2).compactMap { UInt8(String(digits[$0...$0 + 1]), radix: 16) }
		guard bytes.count * 2 == digits.count, let value = String(bytes: bytes, encoding: .utf8) else { return nil }
		switch parts[2] {
		case "open": self = .open(value)
		case "copy": self = .copy(value)
		case "wear": self = .wear(value)
		case "type": self = .type(value)
		default: return nil
		}
	}
}

/// What a widget shows, ready to be drawn: every number, scale, text and sentence is chosen here.
public struct WidgetPage: Sendable {
	/// The color of a text or of a mark.
	public enum Ink: Sendable { case ink, dim, accent, warm }

	/// How a text stands out: the word of the day, a sentence, a line of its own or a small one.
	public enum Weight: Sendable { case huge, title, line, small }

	public struct Head: Equatable, Sendable {
		public let symbol, name, about: String
	}

	/// A difference with what was before; `way` is its sign, which an arrow says without a color.
	public struct Change: Equatable, Sendable {
		public let text, against: String
		public let way: Int
	}

	/// A number under its name, with its icon, what it is and what it was.
	public struct Box: Equatable, Sendable {
		public let symbol, name, value, unit, note: String
		/// The sign of the note when it is a change: 1, -1 or 0.
		public let way: Int
	}

	/// A part of a whole.
	public struct Part: Equatable, Sendable {
		public let name, value: String
		/// Out of 100.
		public let share: Int
	}

	/// A key of a picture of the keyboard.
	public struct Cap: Equatable, Sendable {
		public let text: String
		/// How often it is used, from 0 to 1 for the most used one; nil for the one that must be seen.
		public let heat: Double?
	}

	/// The keys of a layout, row by row, with how far each row starts, in keys.
	public struct Keys: Equatable, Sendable {
		public let rows: [[Cap]]
		public let starts: [Double]
		/// How many keys the picture is wide.
		public let width: Double
	}

	public struct Tile: Equatable, Sendable {
		public let symbol, text: String
		/// What VoiceOver says of it.
		public let spoken: String
		public let link: WidgetLink
		public let isOn: Bool
		/// Its own colors, for a theme.
		public let theme: ThemeColors?
	}

	public struct ThemeColors: Equatable, Sendable {
		public let back, key, accent, ink: Tone
	}

	public struct Month: Equatable, Sendable {
		public let week: Int
		public let name: String
	}

	/// Where a shape of a chart is told by its place, « first » and « last » say what its ends are.
	public indirect enum Block: Sendable {
		case text(String, Weight, Ink)
		/// A number with its unit beside it, and its change.
		case figure(value: String, unit: String, Change?)
		/// A number in the middle of its place, as large as it can be.
		case big(value: String, unit: String)
		/// A line through the values that are known, nil being a hole.
		case line([Double?], first: String, last: String)
		/// Bars from 0 to 1; `now` stands out.
		case bars([Double?], labels: [String], now: Int)
		case ring(share: Double, value: String, unit: String)
		case gauge(Double)
		case parts([Part], isNamed: Bool)
		case ranks([Part])
		case week([Bool?], labels: [String], today: Int)
		/// One square for each day, week after week, from 0 to 4; nil where there is none.
		case squares([Int?], months: [Month], less: String, more: String)
		case keys(Keys)
		case boxes([Box], columns: Int)
		case tiles([Tile], columns: Int)
		/// An icon in its square, a name and what it is about.
		case badge(symbol: String, name: String, about: String, Ink)
		/// What the user types, drawn as a key.
		case key(String)
		case button(String)
		/// The eight fingers from left to right, and the share of each hand.
		case hands(fingers: [Double?], values: [String], sides: [Part])
		case beside([Block], [Block])
	}

	public let head: Head?
	public let blocks: [Block]
	/// What VoiceOver says of the whole widget.
	public let spoken: String
	public let link: WidgetLink
	/// The days of a column of squares.
	public static let week = DayNumber.week

	/// Whether iOS must hide it while the phone is locked.
	public let isPrivate: Bool
	/// Whether it only says why it has nothing to show.
	public let isSilent: Bool

	/// Whether a part of it does something else than the whole when it is touched.
	public var isTouchedInside: Bool {
		blocks.contains { block in
			if case .tiles = block { return true }
			return false
		}
	}
}
