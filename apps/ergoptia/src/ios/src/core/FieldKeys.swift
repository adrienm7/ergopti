// apps/ergoptia/src/ios/src/core/FieldKeys.swift

/// The keys a field asks for: « / » and « .com » beside Space for the address of a site, « @ » and « .com » for that of a
/// person. Space, of no use there, gives them their place, so that no other key moves (FieldKeys.java).
public enum FieldKeys {
	static let end = ".com"
	private static let ends = [".fr", ".org", ".net", ".eu", ".be", ".ch", ".ca"]
	/// How wide each one is, in keys and as a share of Space, which keeps the larger half; none on a Space too narrow.
	static let (width, share): (Float, Float) = (1.1, 0.27)
	static let least: Float = 2

	/// What stands at the left of Space in this field, or nil for a text like another.
	static func first(_ field: FieldKind) -> String? {
		switch field {
		case .address: return "/"
		case .mail: return "@"
		case .text, .search, .numbers: return nil
		}
	}

	/// What a long press on a key that writes this text gives besides, its own text first; nothing for the others.
	static func choices(_ text: String?) -> [String] { text == end ? [end] + ends : [] }
}

/// The signs a long press opens in a row over its key: where they stand, and which one a finger points at.
public struct HeldChoices: Sendable {
	/// The width and the height of one, and what stays free around the row, in points.
	public static let (cell, height, margin) = (46.0, 54.0, 2.0)
	/// The first one that is not the key itself, which the finger points at until it slides.
	private static let first = 1

	public let texts: [String]
	/// The left end of the row.
	public let left: Double
	public private(set) var picked = HeldChoices.first
	/// Where the finger stood when the row opened.
	private let start: Double

	/// - Parameters:
	///   - middle: The middle of the key.
	///   - width: That of the keyboard; the last signs that do not fit are left out.
	init?(_ texts: [String], over middle: Double, finger: Double, in width: Double) {
		let count = min(texts.count, Int((width - 2 * HeldChoices.margin) / HeldChoices.cell))
		guard count > HeldChoices.first else { return nil }
		self.texts = Array(texts.prefix(count))
		start = finger
		let wanted = middle - HeldChoices.cell * (Double(HeldChoices.first) + 0.5)
		left = max(HeldChoices.margin, min(width - HeldChoices.margin - HeldChoices.cell * Double(count), wanted))
	}

	/// A finger slides: a cell of its way is a sign of the row, whose ends it does not leave.
	/// - Returns: Whether it points at another one.
	public mutating func follow(_ x: Double) -> Bool {
		let before = picked
		let place = HeldChoices.first + Int(((x - start) / HeldChoices.cell).rounded())
		picked = max(0, min(texts.count - 1, place))
		return picked != before
	}

	public var text: String { texts[picked] }
}
