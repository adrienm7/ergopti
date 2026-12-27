// apps/ergoptia/src/ios/src/core/Clips.swift

import Foundation

/// The copied texts the keyboard keeps: how many, for how long, and which ones a search finds.
/// The limits and the kinds are those both phones share (clipboard.json).
public struct Clips: Sendable {
	public struct Clip: Codable, Equatable, Sendable {
		public let text: String
		/// When it was copied, in seconds since a fixed day.
		public let at: Double
		public var isPinned = false
	}

	/// What a text is, recognized by its form alone.
	public enum Kind: String, CaseIterable, Sendable {
		case text, link, mail, color, code
	}

	/// The shared rules.
	public struct Rules: Decodable, Sendable {
		private struct Form: Decodable, Sendable {
			let name: String
			let pattern: String?
		}

		fileprivate let longest, freshMs, codeMs, most, heaviest: Int
		private let recognizedUpTo: Int
		private let kinds: [String: Form]

		public init(json: Data) throws {
			self = try JSONDecoder().decode(Rules.self, from: json)
			for kind in Kind.allCases where kinds[kind.rawValue] == nil { throw KeyboardDataError("clipboard: no kind \(kind)") }
		}

		public func name(_ kind: Kind) -> String { kinds[kind.rawValue]!.name }

		public func kind(_ text: String) -> Kind {
			guard text.count <= recognizedUpTo else { return .text }
			let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
			return Kind.allCases.first { kind in
				guard let pattern = kinds[kind.rawValue]?.pattern else { return false }
				return text.range(of: "^(?:\(pattern))$", options: .regularExpression) != nil
			} ?? .text
		}
	}

	private static let day = 24.0 * 3600
	/// The last one copied first.
	public private(set) var all: [Clip]
	/// The days a text is kept; 0 keeps everything, less keeps nothing.
	private let days: Int
	public let rules: Rules

	/// - Parameter now: The time as `Clip.at` counts it: what is past its time is forgotten at once.
	public init(_ all: [Clip], days: Int, rules: Rules, now: Double) {
		(self.all, self.days, self.rules) = (all, days, rules)
		trim(now)
	}

	/// Whether texts are kept at all.
	public var isOn: Bool { days >= 0 }

	/// A code of four to eight digits, alone or in a message, spaced or not.
	private static let codeForm = #"(?<![\d.,/:+])(?<!\d[ -])\d(?:[  -]?\d){3,7}(?![  -]?\d|[/:]|[.,]\d)"#
	/// What a field of numbers takes as it is.
	private static let numberForm = #"^[\d+*#., /:()-]{1,30}$"#
	/// A longer text is no message with a code.
	private static let longestMessage = 1000

	/// The digits of the code a copied text holds, or nil when it holds none or several.
	public static func code(in text: String) -> String? {
		guard text.count <= longestMessage, let found = text.range(of: codeForm, options: .regularExpression),
			text.range(of: codeForm, options: .regularExpression, range: found.upperBound..<text.endIndex) == nil
		else { return nil }
		return text[found].filter(\.isNumber)
	}

	/// A copied text that is a number and nothing else, or nil.
	static func number(_ text: String) -> String? {
		let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
		return text.range(of: numberForm, options: .regularExpression) == nil ? nil : text
	}

	/// The text the bar offers for being just copied: it is read when the keyboard opens, since iOS tells no time.
	public func fresh(_ now: Double) -> String? {
		all.first.flatMap { now - $0.at < Double(rules.freshMs) / 1000 ? $0.text : nil }
	}

	private mutating func trim(_ now: Double) {
		if !isOn { return all = [] }
		// A number received to prove who one is serves once: it leaves long before the others.
		all.removeAll { clip in
			let age = now - clip.at
			return !clip.isPinned
				&& ((days > 0 && age > Double(days) * Clips.day) || (age > Double(rules.codeMs) / 1000 && rules.kind(clip.text) == .code))
		}
		var (count, weight) = (0, 0)
		all = all.filter { clip in
			if clip.isPinned { return true }
			(count, weight) = (count + 1, weight + clip.text.count)
			return count <= rules.most && weight <= rules.heaviest
		}
	}

	/// Keeps a text just copied, once and first; one that was pinned stays so.
	public mutating func add(_ text: String, now: Double) {
		guard isOn, text.count <= rules.longest, text.contains(where: { !$0.isWhitespace }) else { return }
		let isPinned = all.first { $0.text == text }?.isPinned ?? false
		all.removeAll { $0.text == text }
		all.insert(Clip(text: text, at: now, isPinned: isPinned), at: 0)
		trim(now)
	}

	public mutating func pin(_ text: String, _ isPinned: Bool) {
		for i in all.indices where all[i].text == text { all[i].isPinned = isPinned }
	}

	public mutating func remove(_ text: String) { all.removeAll { $0.text == text } }

	/// Forgets everything but what is pinned.
	public mutating func clear() { all.removeAll { !$0.isPinned } }

	/// The texts that have every word typed, or words that begin so, the pinned ones first. A text is also found by its kind.
	public func found(_ search: String) -> [Clip] {
		let asked = Emojis.split(search)
		let kept = asked.isEmpty ? all : all.filter { clip in
			let words = Emojis.split(clip.text + " " + rules.name(rules.kind(clip.text)))
			return asked.allSatisfy { start in words.contains { $0.hasPrefix(start) } }
		}
		return kept.filter(\.isPinned) + kept.filter { !$0.isPinned }
	}
}
