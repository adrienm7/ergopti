// apps/ergoptia/src/ios/src/core/RowKeys.swift

import Foundation

/// The keys of a row as the user arranges them, read from its text and written back in the same one (Bottom.java).
public struct RowKeys: Equatable, Sendable {
	/// An action to put in a row, and how it is called.
	public struct Action: Decodable, Identifiable, Hashable, Sendable {
		public let id: String
		public let name: String
	}

	/// A row ready to be taken.
	public struct Model: Decodable, Hashable, Sendable {
		public let name, why, keys: String
	}

	public struct Item: Equatable, Identifiable, Sendable {
		/// Tells it apart in the list while the row changes.
		public let id: Int
		/// The action, or `text` for a key of the user's own.
		public let action: String
		public var width: Double
		/// What a key of the user's own writes, and what is drawn on it.
		public var text = ""
		public var label = ""

		public var isText: Bool { action == RowKeys.text }
		/// Where a split keyboard cuts the row: no key, and no width.
		public var isCut: Bool { action == RowKeys.cut }
	}

	public static let widths = 0.6...9
	static let text = "text"
	static let cut = "|"
	private static let even = "even"

	public private(set) var items: [Item] = []
	/// Whether the keys have one width, Space aside.
	public var isEven: Bool
	private var next = 0

	public init(_ row: String) {
		let parts = row.split(separator: ",").map(RowKeys.read)
		isEven = parts.contains { $0.names[0] == RowKeys.even }
		for (names, width) in parts where names[0] != RowKeys.even && !names[0].isEmpty {
			add(names[0], width: width)
			if names.count == 3 {
				(items[items.count - 1].text, items[items.count - 1].label) = (RowKeys.decoded(names[1]) ?? "", RowKeys.decoded(names[2]) ?? "")
			}
		}
	}

	/// The names and the width of a key, « text=what=label:width ». A row may come from a file written by hand: whatever is
	/// between two commas gives a name, an empty one at worst, and a width that can be drawn.
	static func read(_ key: some StringProtocol) -> (names: [String], width: Double) {
		let sides = key.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
		let width = sides.count > 1 ? Double(sides[1]) ?? 1 : 1
		return (sides[0].split(separator: "=", omittingEmptySubsequences: false).map(String.init), width.isNaN ? 1 : held(width))
	}

	private static func held(_ width: Double) -> Double { min(max(width, widths.lowerBound), widths.upperBound) }

	/// The row as the settings hold it. A key of the user's own that writes nothing is no key.
	public var row: String {
		((isEven ? [RowKeys.even] : []) + items.filter { !$0.isText || !$0.text.isEmpty }.map { item in
			if item.isCut { return RowKeys.cut }
			let own = item.isText ? "=\(RowKeys.encoded(item.text))=\(RowKeys.encoded(item.label))" : ""
			return "\(item.action)\(own):\(RowKeys.short(item.width))"
		}).joined(separator: ",")
	}

	private static func short(_ width: Double) -> String {
		let width = (width * 100).rounded() / 100
		return width == width.rounded() ? "\(Int(width))" : "\(width)"
	}

	private static let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_*")

	private static func encoded(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: plain)! }

	/// Android writes a space as « + ».
	static func decoded(_ text: String) -> String? { text.replacingOccurrences(of: "+", with: " ").removingPercentEncoding }

	public mutating func add(_ action: String, width: Double = 1) {
		items.append(Item(id: next, action: action, width: RowKeys.held(width)))
		next += 1
	}

	public mutating func remove(_ places: IndexSet) { for place in places.sorted(by: >) { items.remove(at: place) } }

	/// Moves keys to stand before the one at a place, as a list of iOS says it.
	public mutating func move(_ places: IndexSet, to place: Int) {
		let moved = places.map { items[$0] }
		let before = place - places.filter { $0 < place }.count
		remove(places)
		items.insert(contentsOf: moved, at: before)
	}

	public mutating func change(_ item: Item) {
		if let place = items.firstIndex(where: { $0.id == item.id }) { items[place] = item }
	}
}
