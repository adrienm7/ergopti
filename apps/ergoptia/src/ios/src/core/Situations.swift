// apps/ergoptia/src/ios/src/core/Situations.swift

/// Where the keyboard may be: on a narrow or a wide window, upright or on its side. A setting may have an exception in
/// each; it is stored beside the general value, under « situation@setting ». The same rules and the same cases as Android
/// (Situation.java).
public struct Situations: Decodable, Sendable {
	public struct Situation: Decodable, Identifiable, Sendable {
		public let id, name, help: String
		/// Why iOS lacks it, for one it lacks.
		public let reason: String?
	}

	/// What a situation has instead of the general value until the user chooses there.
	struct Usual: Decodable, Sendable {
		let situation, setting: String
		let value: SettingsCatalog.Value
	}

	struct Limit: Decodable, Sendable {
		/// How much narrower a wide window must get to be narrow again, in points.
		let steady: Double
	}

	/// The measures of this screen drawn beside the limit, in points: `room` is the share of the width the widest limit takes.
	public struct Drawing: Decodable, Sendable {
		public let high, line, round, dash, room, most: Double
	}

	let limit: Limit
	public let drawing: Drawing
	let table, mark: String
	public let situations, lacks: [Situation]
	let usual: [Usual]
	/// The settings that may have an exception, and the pages they stand on.
	public let rows, pages: [String]

	/// The setting that says from which width a window is wide.
	public static let from = "wideFrom"
	private static let (wide, narrow) = ("wide_", "narrow_")

	/// The name under which an exception is stored.
	public func key(_ situation: String, _ setting: String) -> String { situation + mark + setting }

	/// The two parts of such a name, or nil for a general value.
	func parts(_ name: String) -> (situation: String, setting: String)? {
		guard let at = name.range(of: mark) else { return nil }
		let situation = String(name[..<at.lowerBound])
		return (situations + lacks).contains { $0.id == situation } ? (situation, String(name[at.upperBound...])) : nil
	}

	/// Whether a window this wide is a wide one; one that was gets a little narrower before it is narrow again.
	public func isWide(_ width: Double, limit from: Int, wasWide: Bool) -> Bool { width >= Double(from) - (wasWide ? limit.steady : 0) }

	static func isWide(_ situation: String) -> Bool { situation.hasPrefix(wide) }

	/// The situation of a window, its sides in points.
	public func screen(_ width: Double, _ height: Double, limit: Int, wasWide: Bool) -> String {
		(isWide(width, limit: limit, wasWide: wasWide) ? Situations.wide : Situations.narrow) + (width > height ? "side" : "upright")
	}
}

extension Settings {
	/// An exception the user made: where, of which row, and the page of that row.
	public struct Exception: Identifiable, Sendable {
		public let situation: String
		public let page: SettingsCatalog.Page
		public let row: SettingsCatalog.Row
		/// The name it is stored under.
		public let id: String
	}

	/// Every exception of a situation, in the order of the pages.
	public func exceptions(in situation: String, _ catalog: SettingsCatalog) -> [Exception] {
		catalog.pages.filter { $0.isHidden != true }.flatMap { page in
			page.rows.compactMap { row in
				let id = situations.key(situation, row.id)
				return has(id) && isChosen(id) ? Exception(situation: situation, page: page, row: row, id: id) : nil
			}
		}
	}

	/// The situations where a row has another value than the general one.
	public func elsewhere(_ row: SettingsCatalog.Row) -> [Situations.Situation] {
		situations.situations.filter { isChosen(situations.key($0.id, row.id)) }
	}

	/// The keyboard is somewhere else, what comes first told first.
	/// - Returns: Whether a setting has another value there.
	public mutating func move(to places: [String]) -> Bool {
		guard places != now else { return false }
		let before = self
		now = places
		return situations.rows.contains { has($0) && self[$0] != before[$0] }
	}
}
