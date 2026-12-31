// apps/ergoptia/src/ios/src/core/FeedbackChoices.swift

import Foundation

/// What the user chose for each event, for the hand or for the ear: a text by event, by group (« group_words ») or for all
/// of them, so that one line changes many. An event that says nothing follows its group, and a group its usual self.
public struct FeedbackChoices: Equatable, Sendable {
	/// As the group, or what it is until the user chooses; nothing; what the keys have.
	public static let group = "group"
	public static let usual = "usual"
	public static let none = "none"
	public static let main = "main"
	/// The name of the choice for every event that is usually felt, and how that of a group begins.
	public static let all = "all"
	public static let ofGroup = "group_"

	private var chosen: [String: String]

	/// - Parameter text: What is stored: an object of texts.
	public init(_ text: String) throws { chosen = try JSONDecoder().decode([String: String].self, from: Data(text.utf8)) }

	/// What an event says, or a group, or all of them. What says nothing is not written: the text stays as short as what
	/// was chosen.
	public subscript(id: String) -> String {
		get { chosen[id] ?? FeedbackChoices.silent(id) }
		set { chosen[id] = newValue == FeedbackChoices.silent(id) ? nil : newValue }
	}

	private static func silent(_ id: String) -> String { id == all ? main : id.hasPrefix(ofGroup) ? usual : group }

	public var written: String {
		get throws {
			let encoder = JSONEncoder()
			encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
			return String(decoding: try encoder.encode(chosen), as: UTF8.self)
		}
	}

	/// What an event gives: nothing, what the keys have, or the name of a vibration or of a sound.
	/// - Parameter usually: Whether it gives something until the user chooses.
	func of(_ event: FeedbackCatalog.Event, usually: Bool, exists: (String) -> Bool) -> String {
		func kept(_ choice: String?) -> String? {
			guard let choice, choice != FeedbackChoices.group, choice != FeedbackChoices.usual else { return nil }
			return choice == FeedbackChoices.none || choice == FeedbackChoices.main || exists(choice) ? choice : nil
		}
		let own = chosen[event.id]
		if let choice = kept(own) { return choice }
		// « usual » said of one event keeps it out of what its group does.
		if own != FeedbackChoices.usual, let choice = kept(chosen[FeedbackChoices.ofGroup + event.group]) { return choice }
		guard usually else { return FeedbackChoices.none }
		return kept(chosen[FeedbackChoices.all]) ?? FeedbackChoices.main
	}
}

/// The last event that was given on one side, the hand or the ear, for those that come together.
struct FeedbackMeeting {
	private var last: (rank: Int, isKey: Bool, at: Int)?

	/// Whether this one is given: nothing more important was, at the same moment. Two keys never wait for each other.
	/// - Parameter now: In milliseconds.
	mutating func takes(_ rank: Int, isKey: Bool, now: Int, window: Int) -> Bool {
		if let last, now - last.at < window, rank > last.rank, !(isKey && last.isKey) { return false }
		last = (rank, isKey, now)
		return true
	}
}
