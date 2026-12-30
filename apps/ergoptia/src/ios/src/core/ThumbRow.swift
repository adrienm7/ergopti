// apps/ergoptia/src/ios/src/core/ThumbRow.swift

import Foundation

/// What a key does. The names are those of the Android keyboard, so that a row
/// arranged on one phone reads the same on the other.
public enum KeyKind: String, Sendable, CaseIterable {
	/// Writes what the layout puts there, or a text of its own.
	case character, text
	case space, back, word, shift, alt, page, emoji, star, enter, globe, left, right, hide, tab, clips, settings, layouts
	case undo, redo, speak, copy, paste, delete, up, down, hands, caps, cut, stand
	/// Leaves the text as it is typed, or not any more.
	case quiet
	case deleteWord = "deleteword"
	case wordLeft = "wordleft"
	case wordRight = "wordright"
}

/// A row of keys as the user arranged it: « key:width » separated by commas,
/// « | » where a split keyboard cuts it.
struct ThumbRow {
	struct Cell {
		var kind: KeyKind
		/// Its share of the row.
		var width: Float
		/// The text a key of the user's own writes, and what is drawn on it.
		var text: String?
		var label: String?
		/// The place on a computer keyboard of a key that the layout writes.
		var code: String?
		/// Two arrows in the height of one key, up over down.
		var isPair = false
	}

	/// Put before a row, it gives its keys one width, Space aside.
	private static let even = "even"
	private static let cut = "|"
	private static let pair = "updown"
	/// Before a place of the layout, for « the key that stands there on a computer ».
	static let ofLayout = "layout"

	/// The parts a split keyboard shares between the hands: one or two.
	var parts: [[Cell]]
	let isEven: Bool

	/// Reads a row; a key this system lacks, for instance dictation, is left out.
	init(_ text: String) {
		var parts: [[Cell]] = [[]]
		var isEven = false
		for item in text.split(separator: ",") {
			if item == ThumbRow.even {
				isEven = true
			} else if item == ThumbRow.cut {
				parts.append([])
			} else if let cell = ThumbRow.cell(item) {
				parts[parts.count - 1].append(cell)
			}
		}
		self.isEven = isEven
		self.parts = parts
	}

	private static func cell(_ item: Substring) -> Cell? {
		let sides = item.split(separator: ":", maxSplits: 1)
		let width = sides.count > 1 ? Float(sides[1]) ?? 1 : 1
		let names = sides[0].split(separator: "=", omittingEmptySubsequences: false)
		if names[0] == ThumbRow.pair { return Cell(kind: .up, width: width, isPair: true) }
		if names[0] == ofLayout, names.count > 1 { return Cell(kind: .character, width: width, code: String(names[1])) }
		guard let kind = KeyKind(rawValue: String(names[0])), kind != .character else { return nil }
		guard kind == .text else { return Cell(kind: kind, width: width) }
		guard names.count > 1, let text = RowKeys.decoded(String(names[1])), !text.isEmpty else { return nil }
		let label = names.count > 2 ? RowKeys.decoded(String(names[2])) : nil
		return Cell(kind: .text, width: width, text: text, label: label.flatMap { $0.isEmpty ? nil : $0 })
	}

	func has(_ kind: KeyKind) -> Bool { parts.joined().contains { $0.kind == kind } }
}
