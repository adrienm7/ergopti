// apps/ergoptia/src/ios/src/core/Addresses.swift

import Foundation

/// The e-mail addresses the user types: remembered whole, the last one first, and offered again. What an address is and
/// which ones are offered is that of the other systems (learned_addresses.lua), whose cases the tests replay.
public struct Addresses: Sendable {
	/// What both phones share (mail.json).
	public struct Rules: Decodable, Sendable {
		let most, shortest: Int
		let domains: [String]

		public init(json: Data) throws { self = try JSONDecoder().decode(Rules.self, from: json) }

		init(most: Int, shortest: Int, domains: [String]) { (self.most, self.shortest, self.domains) = (most, shortest, domains) }
	}

	private static let outside = Set(" \t\r\n,;:<>()\"")
	private static let shortestEnding = 2

	public private(set) var all: [String]
	private let rules: Rules

	public init(_ all: [String], rules: Rules) { (self.all, self.rules) = (all, rules) }

	/// Whether a text is a whole address.
	public static func isAddress(_ text: String) -> Bool {
		let sides = text.split(separator: "@", omittingEmptySubsequences: false)
		guard sides.count == 2, !sides[0].isEmpty, !text.contains(where: outside.contains) else { return false }
		let parts = sides[1].split(separator: ".", omittingEmptySubsequences: false)
		guard parts.count > 1, parts.allSatisfy({ !$0.isEmpty }), let ending = parts.last else { return false }
		return ending.count >= shortestEnding && !ending.contains(where: \.isNumber)
	}

	/// The beginning of an address without the capital a sentence gave it; a capital elsewhere was meant.
	static func small(_ typed: String) -> String {
		let rest = String(typed.dropFirst())
		return rest == Casing.lower(rest) ? Casing.lower(typed) : typed
	}

	/// - Returns: Whether something changed.
	@discardableResult
	public mutating func learn(_ address: String) -> Bool {
		guard Addresses.isAddress(address), all.first != address else { return false }
		all = Array(([address] + all.filter { $0 != address }).prefix(rules.most))
		return true
	}

	public mutating func forget(_ address: String) { all.removeAll { $0 == address } }

	/// The addresses that what is typed begins: the known ones, then what is before the @ with the domains of the known ones
	/// and the common ones.
	/// - Parameter isField: Whether the field takes an address: they are then offered from the first letter.
	public func starting(_ typed: String, isField: Bool, max: Int) -> [String] {
		guard isField || typed.count >= rules.shortest else { return [] }
		let start = Casing.lower(typed)
		var offered = all.filter { Casing.lower($0).hasPrefix(start) && $0.count > typed.count }
		let sides = typed.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false)
		if sides.count == 2, !sides[0].isEmpty {
			let (own, begun) = (Addresses.small(String(sides[0])), Casing.lower(String(sides[1])))
			let known = all.compactMap { $0.split(separator: "@").last.map(String.init) }
			for domain in known + rules.domains where domain.hasPrefix(begun) && domain != begun {
				let address = "\(own)@\(domain)"
				if !offered.contains(address) { offered.append(address) }
			}
		}
		return Array(offered.prefix(max))
	}
}
