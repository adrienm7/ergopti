// apps/ergoptia/src/ios/src/core/LearnedWords.swift

import ErgoptiDictionary
import Foundation

/// A word the user's typing taught, as the keyboard tells the app.
public struct LearnedWord: Codable, Equatable, Identifiable, Sendable {
	public let word: String
	public let times: Int
	/// Its place among the uses: the greatest is that of the word typed last.
	public let last: Int
	/// The day it was typed last, counted from 1970; nil for a word learned before the days were kept.
	public let day: Int?
	/// Whether no correction may write another word instead.
	public let isKept: Bool

	public var id: String { word }

	/// The day of a moment, as `day` counts it.
	public static func day(_ date: Date = Date()) -> Int { Int(date.timeIntervalSince1970 / 86400) }

	/// How often it was typed, when last, and whether it is offered yet.
	/// - Parameter least: How many times a word is typed before it is offered.
	public func used(least: Int, today: Int = LearnedWord.day()) -> String {
		let when = day.map { day -> String in
			switch today - day {
			case ...0: return ", aujourd’hui"
			case 1: return ", hier"
			case let ago: return Texts.Words.daysAgo.with("days", ago)
			}
		}
		return Texts.Words.written.with("times", times).with("when", when ?? "") + (times < least ? Texts.Words.notYet : "")
	}
}

/// What the user wants of a word or of an address. The app cannot touch what the keyboard learned: it asks, and the
/// keyboard does it when it opens. The last wish for a word takes the place of those before.
public struct Wish: Codable, Equatable, Sendable {
	public enum State: Codable, Equatable, Sendable {
		/// Known, as if it had been typed that many times.
		case known(times: Int, isKept: Bool)
		case forgotten
		/// Never offered, nor written by a correction.
		case banned
	}

	public let state: State
	public let date: Date

	public init(_ state: State, date: Date = Date()) { (self.state, self.date) = (state, date) }

	/// Those still to do: asked since the keyboard wrote what it knows, and since the user last asked to forget it all.
	public static func left(_ wishes: [String: Wish], since written: Date?, forgotten: Date?) -> [String: Wish] {
		let least = max(written ?? .distantPast, forgotten ?? .distantPast)
		return wishes.filter { $0.value.date >= least }
	}
}

/// The learned words as the app shows them: those the keyboard knew when it last wrote them, and what was asked since.
public struct LearnedList: Sendable {
	public enum Order: String, CaseIterable, Sendable {
		case frequent = "Fréquents"
		case recent = "Récents"
		case alphabet = "De A à Z"
	}

	/// The most typed first.
	public private(set) var words: [LearnedWord]
	/// The words never offered, in alphabetical order.
	public private(set) var banned: [String]

	/// - Parameter wishes: Those the keyboard has not done yet.
	public init(words: [LearnedWord], banned: [String], wishes: [String: Wish]) {
		var known = Dictionary(uniqueKeysWithValues: words.map { ($0.word, $0) })
		var away = Set(banned)
		var last = words.map(\.last).max() ?? 0
		for (word, wish) in wishes.filter({ !Addresses.isAddress($0.key) }).sorted(by: { ($0.value.date, $0.key) < ($1.value.date, $1.key) }) {
			known[word] = nil
			away.remove(word)
			switch wish.state {
			case .known(let times, let isKept):
				last += 1
				known[word] = LearnedWord(word: word, times: times, last: last, day: LearnedWord.day(wish.date), isKept: isKept)
			case .banned: away.insert(word)
			case .forgotten: break
			}
		}
		self.words = known.values.sorted { ($0.times, $0.last) > ($1.times, $1.last) }
		self.banned = away.sorted()
	}

	/// The words that hold some letters, whatever their accents, in an order.
	public func found(_ asked: String, _ order: Order) -> [LearnedWord] {
		let asked = SettingsFinder.plain(asked.trimmingCharacters(in: .whitespaces))
		let found = asked.isEmpty ? words : words.filter { SettingsFinder.plain($0.word).contains(asked) }
		switch order {
		case .frequent: return found
		case .recent: return found.sorted { $0.last > $1.last }
		case .alphabet: return found.sorted { (SettingsFinder.plain($0.word), $0.word) < (SettingsFinder.plain($1.word), $1.word) }
		}
	}

	/// What a word is now: asking for it again takes back any wish.
	public func state(_ word: String) -> Wish.State {
		if banned.contains(word) { return .banned }
		return words.first { $0.word == word }.map { .known(times: $0.times, isKept: $0.isKept) } ?? .forgotten
	}

	/// The words as a file holds them, those never offered at the end.
	public func file(_ rules: LearnedRules) -> String { LearnedFile.text(times: times, never: away, rules.limits) }

	private var away: Set<String> { Set(banned.map(LearnedFile.key)) }

	private var times: [String: Int] { Dictionary(uniqueKeysWithValues: words.map { ($0.word, $0.times) }) }

	/// What the words of a file change here: they are added to those known, and what is already said here wins.
	/// - Parameter least: How many times a word is typed before it is offered.
	public func change(_ file: LearnedFile, _ rules: LearnedRules, least: Int) -> LearnedFile.Change {
		file.change(
			.init(
				times: times, never: away, room: max(0, rules.mostKept - words.count),
				neverRoom: max(0, rules.limits.mostNever - banned.count), least: least))
	}
}

extension LearnedList {
	/// What to ask of the keyboard once a file is read, nothing when it is left alone, and what to say of it.
	public func bring(_ data: Data, _ rules: LearnedRules, least: Int) -> (states: [String: Wish.State], said: String) {
		do throws(LearnedFile.Refusal) {
			let change = change(try rules.file(data), rules, least: least)
			return (change.states, change.said)
		} catch { return ([:], error.said) }
	}
}

/// Which words the user may add by hand, and how a file gives them.
public struct LearnedRules: Sendable {
	/// Shorter, a word is typed faster than it is chosen.
	private static let shortest = Tuning.Learned.shortest
	private static let inside: Set<Character> = ["'", "’", "-"]

	private let longest: Int
	private let letters: Letters
	/// The most words the keyboard keeps.
	var mostKept: Int
	/// What a file may hold, the same on every system.
	var limits = LearnedFile.Limits(
		header: Tuning.Learned.fileHeader, version: Tuning.Learned.fileVersion, bytes: Tuning.Learned.importMostBytes, shortest: Tuning.Learned.shortest, longest: Tuning.Learned.longest,
		mostTimes: Tuning.Learned.mostTimes, usualTimes: Tuning.Learned.usualTimes, mostNever: Tuning.Learned.mostWords)

	/// - Parameters:
	///   - charset: The content of charset.txt.
	///   - rules: The content of context.toml.
	public init(charset: String, rules: String) throws {
		letters = try Letters(charset)
		let rules = try Rules(rules)
		(longest, mostKept) = (try rules.number("learning.max_word_length"), try rules.number("learning.max_entries"))
	}

	/// Why a text can be no learned word, or nil when it can.
	public func refusal(_ word: String) -> String? {
		if word.count < LearnedRules.shortest { return Texts.Words.tooShort.with("count", LearnedRules.shortest) }
		if word.count > longest { return Texts.Words.tooLong.with("count", longest) }
		if word.contains(where: \.isNumber) { return Texts.Words.digit }
		if word.first?.isLetter != true || !word.allSatisfy({ $0.isLetter || LearnedRules.inside.contains($0) }) {
			return Texts.Words.severalWords
		}
		return letters.toLower(Units(word.utf16)) == nil ? Texts.Words.unknownSign : nil
	}

	/// The words of a file as the keyboard keeps them.
	/// - Throws: Why the whole file is left alone.
	public func file(_ data: Data) throws(LearnedFile.Refusal) -> LearnedFile {
		try LearnedFile(data, limits).kept { word in
			let lower = LearnedFile.key(word)
			return refusal(lower) == nil ? lower : nil
		}
	}
}

extension LearnedFile.Change {
	/// What to say of it, a line for each figure that is not zero.
	public var said: String {
		[
			(added, Texts.Learned.importedAdded), (raised, Texts.Learned.importedRaised), (never.count, Texts.Learned.importedNever),
			(known, Texts.Learned.importedKnown), (full, Texts.Learned.importedFull), (refused, Texts.Learned.importedRefused)
		].filter { $0.0 > 0 }.map { $1.with("count", $0) }.joined(separator: "\n")
	}

	/// What it asks of the keyboard.
	public var states: [String: Wish.State] {
		var all: [String: Wish.State] = times.mapValues { .known(times: $0, isKept: true) }
		for word in never { all[word] = .banned }
		return all
	}
}

extension LearnedFile.Refusal {
	public var said: String {
		switch self {
		case .tooBig: return Texts.Learned.importTooBig
		case .notText: return Texts.Learned.importNotText
		case .newer: return Texts.Learned.importNewer
		case .empty: return Texts.Learned.importEmpty
		}
	}
}
