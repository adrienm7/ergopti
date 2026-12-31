// apps/ergoptia/src/ios/src/core/LearnedBook.swift

import Foundation

/// The pages of the learned words and addresses without their views: what the keyboard told the app, what was asked since,
/// and what each action of the user asks of the keyboard.
public struct LearnedBook {
	/// What the keyboard learned from the user, as it writes it for the app.
	public struct Known: Codable, Sendable {
		public let words: [LearnedWord]
		public let banned: [String]
		public let addresses: [String]
		/// Whether the words learned before were damaged and set aside; nil from an earlier version.
		public let isDamaged: Bool?

		public init(words: [LearnedWord], banned: [String], addresses: [String], isDamaged: Bool) {
			(self.words, self.banned, self.addresses, self.isDamaged) = (words, banned, addresses, isDamaged)
		}
	}

	/// What an action asks, or why it asks nothing.
	public enum Answer: Equatable {
		/// What becomes of each word, and what is said of it.
		case asks([String: Wish.State], said: String)
		case refused(String)
	}

	/// What was asked last, to take it back.
	public struct Done: Equatable {
		public let said: String
		/// What each word was before.
		public let before: [String: Wish.State]
	}

	/// The words the keyboard knew when it last closed, with what was asked since.
	public let list: LearnedList
	/// The addresses typed, without those the user asked to forget since; nil when the keyboard could not tell.
	public let addresses: [String]?
	/// Whether the keyboard told what it knows, which iOS lets it do with full access only.
	public let isTold: Bool
	public let isDamaged: Bool
	/// How many times a word added by hand counts as typed: enough to be offered, whatever the user chooses.
	private let added: Int

	/// - Parameters:
	///   - known: What the keyboard wrote last, and when; nil when it never could.
	///   - wishes: What was asked of it.
	///   - catalog: The one that says after how many times a word may be offered.
	public init(_ known: (known: Known, date: Date)?, _ wishes: [String: Wish], _ settings: Settings, _ catalog: SettingsCatalog) {
		func isForgotten(_ asked: Date?) -> Bool { known.map { known in asked.map { $0 >= known.date } ?? false } ?? true }
		let hasWords = !isForgotten(settings.forgotten)
		list = LearnedList(
			words: hasWords ? known!.known.words : [], banned: hasWords ? known!.known.banned : [],
			wishes: Wish.left(wishes, since: known?.date, forgotten: settings.forgotten))
		addresses = known.map { known, date in
			isForgotten(settings.forgottenAddresses) ? [] : known.addresses.filter { (wishes[$0]?.date ?? .distantPast) < date }
		}
		(isTold, isDamaged) = (known != nil, known?.known.isDamaged == true)
		var most = 0
		for case .number(let times) in catalog.row("learnTimes")!.values! { most = max(most, times) }
		added = most
	}

	// ======= What the pages say =======

	/// What stands beside the way to the words.
	public var wordCount: String { isTold ? "\(list.words.count)" : "" }

	/// What stands beside the way to the addresses.
	public var addressCount: String { addresses.map { "\($0.count)" } ?? "" }

	/// How many words were found, or why none was.
	public static func said(_ count: Int, asked: String) -> String {
		let asked = asked.trimmingCharacters(in: .whitespaces)
		if count == 0 { return asked.isEmpty ? Texts.Words.none : Texts.Words.noneWith.with("asked", asked) }
		return count == 1 ? Texts.Words.one : Texts.Words.several.with("count", count)
	}

	/// The addresses that hold some letters, and what to say when none is shown.
	public func addresses(with asked: String) -> (found: [String], notice: String?) {
		guard let addresses else { return ([], Texts.Words.needsAccess) }
		let found = addresses.filter { asked.isEmpty || SettingsFinder.plain($0).contains(SettingsFinder.plain(asked)) }
		return (found, found.isEmpty ? asked.isEmpty ? Texts.Words.nothingYet : Texts.Words.nothingFound : nil)
	}

	// ======= What the user asks =======

	public static func forget(_ word: String) -> Answer { .asks([word: .forgotten], said: Texts.Words.forgotten.with("word", word)) }

	public static func ban(_ word: String) -> Answer { .asks([word: .banned], said: Texts.Words.banned.with("word", word)) }

	/// Offers again a word that no longer was: it is as unknown as before it was learned.
	public static func offerAgain(_ word: String) -> Answer { .asks([word: .forgotten], said: Texts.Words.back.with("word", word)) }

	/// Adds a word, or writes one another way; the uses of both add up when the new one was known.
	/// - Parameter word: The one to write another way, or « » for a new one.
	/// - Returns: Nil when nothing changes.
	public func write(_ word: String, as text: String, _ rules: LearnedRules) -> Answer? {
		let now = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
		if let why = rules.refusal(now) { return .refused(why) }
		if now == word { return nil }
		func times(_ word: String) -> Int { list.words.first { $0.word == word }?.times ?? 0 }
		if word.isEmpty {
			return .asks([now: .known(times: max(times(now), added), isKept: true)], said: Texts.Words.added.with("word", now))
		}
		return .asks(
			[word: .forgotten, now: .known(times: max(1, times(word) + times(now)), isKept: true)],
			said: Texts.Words.changed.with("word", word).with("now", now))
	}

	/// Adds the words of a file.
	public func bring(_ data: Data, _ rules: LearnedRules) -> Answer {
		let (words, left) = rules.read(String(decoding: data, as: UTF8.self), added: added)
		if words.isEmpty { return .refused(Texts.Words.readNone) }
		let known = Dictionary(uniqueKeysWithValues: list.words.map { ($0.word, $0.times) })
		let brought = words.count == 1 ? Texts.Words.oneBrought : Texts.Words.brought.with("count", words.count)
		let lines = left == 0 ? "" : left == 1 ? Texts.Words.oneLeft : Texts.Words.left.with("count", left)
		return .asks(
			Dictionary(uniqueKeysWithValues: words.map { ($0.key, .known(times: max(known[$0.key] ?? 0, $0.value), isKept: true)) }),
			said: brought + lines)
	}

	/// What takes back what an answer asks.
	public func done(_ states: [String: Wish.State], said: String) -> Done {
		Done(said: said, before: Dictionary(uniqueKeysWithValues: states.keys.map { ($0, list.state($0)) }))
	}
}
