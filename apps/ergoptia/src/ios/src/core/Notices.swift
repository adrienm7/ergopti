// apps/ergoptia/src/ios/src/core/Notices.swift

import Foundation

/// Which notification comes, and when: the rules of notices.json, that Android follows too. It reads no clock and shows
/// nothing: who asks says the time and what is known.
public struct Notices: Decodable, Sendable {
	struct Rules: Decodable, Sendable {
		/// The hour from which nothing comes as soon as it is true.
		let latest: Int
		/// The minutes one may come late.
		let grace: Int
		/// How many days are planned.
		let days: Int
		let stride: Int
	}

	enum Moment: String, Decodable, Sendable { case hour, after }

	public struct Kind: Decodable, Sendable {
		public let id: String
		let at: Moment
		let fact: String
		let least, rest: Int
		public let opens: String
		let title, text: String
	}

	/// The hour and the days the user chose for one.
	public struct Choice: Equatable, Sendable {
		let hour: Int
		let days: String

		public init(hour: Int, days: String) { (self.hour, self.days) = (hour, days) }
	}

	/// What is known of a day.
	public enum Fact: Equatable, Sendable {
		case number(Int)
		case text(String)
	}

	public struct Due: Equatable, Sendable {
		public let id: String
		public let at: Date
		public let opens, title, text: String
	}

	let rules: Rules
	/// In the order of their importance.
	public let kinds: [Kind]

	public init(json: Data) throws { self = try JSONDecoder().decode(Notices.self, from: json) }

	/// How many days are planned, today included: the facts to bring.
	public var days: Int { rules.days }

	/// What comes in the next days, the first one first.
	///
	/// - Parameters:
	///   - facts: What is known of today, then of each day after it if nothing more is typed; the last one stands for the rest.
	///   - on: The kinds turned on, by their name.
	///   - sent: When each kind last came.
	///   - most: How many the user accepts in a day.
	public func plan(
		_ facts: [[String: Fact]], on: [String: Choice], sent: [String: Date], most: Int, now: Date, calendar: Calendar = Notices.calendar
	) -> [Due] {
		var all: [Due] = []
		let today = calendar.startOfDay(for: now)
		/// The day each kind last came, counted from today.
		var last = sent.mapValues { calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: $0)).day! }
		for index in 0..<rules.days {
			let day = calendar.date(byAdding: .day, value: index, to: today)!
			let known = facts[min(index, facts.count - 1)]
			var room = most - last.values.filter { $0 == index }.count
			for kind in kinds where room > 0 {
				guard let choice = on[kind.id], Notices.falls(choice.days, on: calendar.component(.weekday, from: day)) else { continue }
				if let before = last[kind.id], index < before + kind.rest { continue }
				guard Notices.number(known[kind.fact]) >= kind.least,
					let at = moment(kind, calendar.date(bySettingHour: choice.hour, minute: 0, second: 0, of: day)!, now, calendar)
				else { continue }
				all.append(Due(id: kind.id, at: at, opens: kind.opens, title: Notices.said(kind.title, known), text: Notices.said(kind.text, known)))
				last[kind.id] = index
				room -= 1
			}
		}
		// Two at the same time keep the order of their importance.
		return all.enumerated().sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }.map(\.element)
	}

	/// Which of so many the day has: each day another one, the same on both phones.
	public func pick(_ date: Date, of count: Int, calendar: Calendar = Notices.calendar) -> Int {
		let parts = calendar.dateComponents([.year, .month, .day], from: date)
		var universal = calendar
		universal.timeZone = TimeZone(identifier: "UTC")!
		let days = Int(universal.date(from: parts)!.timeIntervalSince1970) / 86_400
		return (days * rules.stride) % count
	}

	/// The facts of each day to plan. None holds a text the user typed.
	///
	/// - Parameters:
	///   - saved: When a file of the settings was last written.
	///   - newWords: How many words were learned since the user last read their list.
	///   - tricks: The hotstrings one of which is shown each day.
	public func facts(saved: Date, newWords: Int, tricks: [Hotstrings.Entry], now: Date, calendar: Calendar = Notices.calendar) -> [[String: Fact]] {
		let age = calendar.dateComponents([.day], from: calendar.startOfDay(for: saved), to: calendar.startOfDay(for: now)).day!
		return (0..<days).map { index in
			var facts: [String: Fact] = ["backupAge": .number(age + index), "newWords": .number(newWords)]
			if !tricks.isEmpty {
				let trick = tricks[pick(calendar.date(byAdding: .day, value: index, to: now)!, of: tricks.count, calendar: calendar)]
				facts["trick"] = .number(1)
				facts["trigger"] = .text(trick.trigger)
				facts["output"] = .text(trick.output)
			}
			return facts
		}
	}

	/// The hotstrings worth showing: on one line, and short enough to be read at a glance.
	public static func tricks(_ hotstrings: Hotstrings) -> [Hotstrings.Entry] {
		hotstrings.all.filter {
			Lessons.saves($0) >= Lessons.least && !$0.output.contains(where: \.isNewline) && $0.output.count <= Lessons.shown
		}
	}

	/// The calendar of the computers, whatever that of the device.
	public static var calendar: Calendar {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = .current
		return calendar
	}

	/// When one whose hour is `at` comes; nil when it is too late for it.
	private func moment(_ kind: Kind, _ at: Date, _ now: Date, _ calendar: Calendar) -> Date? {
		if at >= now { return at }
		let isLate =
			switch kind.at {
			case .after: calendar.component(.hour, from: now) >= rules.latest
			case .hour: now.timeIntervalSince(at) >= Double(rules.grace) * 60
			}
		return isLate ? nil : now
	}

	/// Whether a day is one of those chosen: all, those of work, those of the end of the week, or one by its number.
	private static func falls(_ days: String, on weekday: Int) -> Bool {
		// Apple counts from Sunday, 1; the choices from Monday, 1.
		let day = (weekday + 5) % 7 + 1
		let isEnd = day > 5
		return switch days {
		case "all": true
		case "work": !isEnd
		case "end": isEnd
		default: Int(days) == day
		}
	}

	private static func number(_ fact: Fact?) -> Int {
		if case .number(let number) = fact { return number }
		return 0
	}

	/// A text with its facts, the digits of a number in groups of three.
	private static func said(_ text: String, _ facts: [String: Fact]) -> String {
		text.replacing(#/\{(\w+)\}/#) { match in
			if case .text(let text) = facts[String(match.1)] { return text }
			return grouped(number(facts[String(match.1)]))
		}
	}

	private static func grouped(_ number: Int) -> String {
		let digits = Array(String(number))
		return digits.indices.reduce(into: "") { all, index in
			if index > 0, (digits.count - index) % 3 == 0 { all += "\u{202f}" }
			all.append(digits[index])
		}
	}
}

/// What the notifications remember, apart from the settings: numbers and dates.
public struct Noticed: Codable, Sendable {
	/// When a file of the settings was last written; the first day of the app when none was.
	public var saved = Date()
	/// How many learned words there were when the user last read their list.
	public var words = 0
	/// When each kind comes, and when it last came.
	public var planned: [String: [Date]] = [:]

	public init() {}
}
