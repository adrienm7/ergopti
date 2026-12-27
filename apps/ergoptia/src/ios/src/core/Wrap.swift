// apps/ergoptia/src/ios/src/core/Wrap.swift

import Foundation

/// The signs that go on both sides of a selected text instead of replacing it: the pairs of the computers, by
/// group (wrap_symbols.json).
public struct Wraps: Sendable {
	private struct File: Decodable {
		struct Group: Decodable {
			let name: String
			let pairs: [[String]]
		}

		let groups: [Group]
	}

	private struct Pair: Sendable {
		let left: String
		let right: String
		let group: String
	}

	private static let noBreak = "\u{00A0}"
	private static let narrow = "\u{202F}"
	private let pairs: [Pair]
	/// The names of the groups, which end those of their settings.
	public let groups: Set<String>

	/// No pair: every sign replaces the selection.
	public init() { (pairs, groups) = ([], []) }

	/// - Parameter json: wraps.json, which make-resources.mjs writes from the catalog of the computers.
	public init(json: Data) throws {
		let file = try JSONDecoder().decode(File.self, from: json)
		pairs = try file.groups.flatMap { group in
			try group.pairs.map { pair in
				guard pair.count == 2 else { throw KeyboardDataError("wraps: \(pair) is no pair") }
				return Pair(left: pair[0], right: pair[1], group: group.name)
			}
		}
		groups = Set(file.groups.map(\.name))
	}

	/// What a sign makes of the selected text, or nil when it replaces it as any key does.
	/// The spaces at both ends of the selection stay outside. When two pairs share a sign, the later one has it.
	/// - Parameters:
	///   - typed: What the key writes, with the space that a French layout puts beside « and ».
	///   - groups: The groups that wrap.
	func wrap(_ selected: String, with typed: String, groups: Set<String>) -> String? {
		let sign = Wraps.trimmed(typed).text
		let inside = Wraps.trimmed(selected)
		if sign.isEmpty || inside.text.isEmpty { return nil }
		let pair = pairs.last { pair in
			groups.contains(pair.group) && [pair.left, pair.right].contains { Wraps.trimmed($0).text.isSame(as: sign) }
		}
		guard let pair else { return nil }
		let space = typed.contains(Character(Wraps.narrow)) ? Wraps.narrow : Wraps.noBreak
		func spaced(_ sign: String) -> String { sign.replacingOccurrences(of: " ", with: space) }
		return inside.lead + spaced(pair.left) + inside.text + spaced(pair.right) + inside.end
	}

	/// A text, and the spaces before and after it.
	private static func trimmed(_ text: String) -> (lead: String, text: String, end: String) {
		func isSpace(_ scalar: Unicode.Scalar) -> Bool { scalar.isWhitespace || scalar.isNoBreak }
		let scalars = text.unicodeScalars
		guard let from = scalars.firstIndex(where: { !isSpace($0) }), let last = scalars.lastIndex(where: { !isSpace($0) }) else {
			return (text, "", "")
		}
		let to = scalars.index(after: last)
		return (String(scalars[..<from]), String(scalars[from..<to]), String(scalars[to...]))
	}
}
