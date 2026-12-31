// apps/ergoptia/src/ios/src/core/widgets/Tally.swift

/// How often each key of a layout and each language served: totals without a date, so that none tells a text. Each kind is
/// counted only while a widget shows it.
public struct Tally: Codable, Equatable, Sendable {
	/// What may be counted, as widgets.json names it.
	public enum Kind: String, Codable, CaseIterable, Sendable { case keys, languages }

	/// From this total all those of its list are halved, so that a new habit takes the place of an old one.
	private let most: Int
	/// By layout, then by key; nil while nothing shows them.
	public private(set) var keys: [String: [String: Int]]?
	public private(set) var languages: [String: Int]?
	/// Whether something was counted since it was read.
	public private(set) var hasChanged = false

	private enum Keys: String, CodingKey { case most, keys, languages }

	/// - Parameters:
	///   - kinds: What the widgets show: anything else is left uncounted.
	///   - before: The totals so far, of which only those kinds are kept.
	public init(_ kinds: Set<Kind>, before: Tally? = nil, most: Int) {
		self.most = most
		keys = kinds.contains(.keys) ? before?.keys ?? [:] : nil
		languages = kinds.contains(.languages) ? before?.languages ?? [:] : nil
	}

	/// Those of the example.
	init(keys: [String: [String: Int]], languages: [String: Int], most: Int) { (self.keys, self.languages, self.most) = (keys, languages, most) }

	public var kinds: Set<Kind> { Set([keys.map { _ in .keys }, languages.map { _ in .languages }].compactMap { $0 }) }

	var countsLanguages: Bool { languages != nil }

	private func added(_ name: String, to list: [String: Int]) -> [String: Int] {
		var list = list
		list[name, default: 0] += 1
		return list[name]! > most ? list.mapValues { $0 / 2 } : list
	}

	mutating func key(_ code: String, of layout: String) {
		guard let keys else { return }
		self.keys![layout] = added(code, to: keys[layout] ?? [:])
		hasChanged = true
	}

	mutating func language(_ code: String) {
		guard let languages else { return }
		self.languages = added(code, to: languages)
		hasChanged = true
	}

	/// What to write now: the kinds whose last widget went since are left out, with what waited here for them.
	public mutating func saved(_ kinds: Set<Kind>) -> Tally {
		if !kinds.contains(.keys) { keys = nil }
		if !kinds.contains(.languages) { languages = nil }
		hasChanged = false
		return self
	}
}
