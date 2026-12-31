// apps/ergoptia/src/ios/src/core/widgets/Exercise.swift

import Foundation

/// The words of the day, to type one after the other. It takes no word but the one asked, and keeps nothing.
public struct Exercise: Equatable, Sendable {
	public let words: [String]
	/// The place of the word to type; past the last one it is over.
	public private(set) var at = 0
	private var from: Date?
	private var to: Date?

	public init(_ words: [String]) { self.words = words }

	public var isOver: Bool { at >= words.count }

	/// Follows what is typed.
	/// - Parameter text: All of the field.
	/// - Returns: What the field must hold now: nothing once the word is there.
	public mutating func typed(_ text: String, now: Date) -> String {
		if from == nil, !text.isEmpty { from = now }
		guard !isOver, text.trimmingCharacters(in: .whitespaces) == words[at] else { return text }
		at += 1
		if isOver { to = now }
		return ""
	}

	/// How long all of them took, in whole seconds, never none.
	public var seconds: Int? {
		guard let from, let to else { return nil }
		return max(1, Int(to.timeIntervalSince(from).rounded()))
	}
}
