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

	/// What it is until the user chooses.
	static let atFirst = FeedbackChoices(chosen: [:])

	private var chosen: [String: String]

	private init(chosen: [String: String]) { self.chosen = chosen }

	/// - Parameter text: What is stored: an object of texts.
	public init(_ text: String) throws { chosen = try JSONDecoder().decode([String: String].self, from: Data(text.utf8)) }

	/// What an event says, or a group, or all of them. What says nothing is not written: the text stays as short as what
	/// was chosen.
	public subscript(id: String) -> String {
		get { chosen[id] ?? FeedbackChoices.silent(id) }
		set { chosen[id] = newValue == FeedbackChoices.silent(id) ? nil : newValue }
	}

	private static func silent(_ id: String) -> String { id == all ? main : id.hasPrefix(ofGroup) ? usual : group }

	public var text: String { FeedbackStyle.text(chosen) }

	/// What an event gives: nothing, what the keys have, or the name of a vibration or of a sound.
	/// - Parameter usually: What it gives until the user chooses: `main`, `none` or a name.
	func of(_ event: FeedbackCatalog.Event, usually: String, exists: (String) -> Bool) -> String {
		func kept(_ choice: String?) -> String? {
			guard let choice, choice != FeedbackChoices.group, choice != FeedbackChoices.usual else { return nil }
			return choice == FeedbackChoices.none || choice == FeedbackChoices.main || exists(choice) ? choice : nil
		}
		let own = chosen[event.id]
		if let choice = kept(own) { return choice }
		// « usual » said of one event keeps it out of what its group does.
		if own != FeedbackChoices.usual, let choice = kept(chosen[FeedbackChoices.ofGroup + event.group]) { return choice }
		if usually == FeedbackChoices.none { return usually }
		let all = kept(chosen[FeedbackChoices.all])
		// What the keys have says nothing of an event with a name of its own, unless nothing at all is wanted.
		return usually == FeedbackChoices.main || all == FeedbackChoices.none ? all ?? usually : usually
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
