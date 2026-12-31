// apps/ergoptia/src/ios/src/core/Statistics.swift

import Foundation

/// How much was typed each day, as the computers count it (the metrics service): numbers alone, never what was
/// written, nor where.
public struct Statistics: Codable, Equatable, Sendable {
	/// What wrote in the place of the user, in the order of `saved`.
	public enum Helper: Int, CaseIterable, Sendable { case hotstring, completion, correction }

	/// What one day adds up to.
	public struct Day: Codable, Equatable, Sendable {
		/// The keys that write or erase, Backspace with them.
		public var keys = 0
		/// The presses on Backspace.
		public var errors = 0
		/// The milliseconds between two keys, without the long pauses.
		public var time = 0
		/// The characters written by a hotstring, a correction or an offer, and those they took the place of.
		public var produced = 0
		public var replaced = 0
		/// Of these, what each helper wrote less what it replaced; none is known of a day written by an earlier version.
		public var saved = [Int](repeating: 0, count: Helper.allCases.count)

		public init() {}

		private enum Keys: String, CodingKey { case keys, errors, time, produced, replaced, saved }

		public init(from decoder: Decoder) throws {
			let day = try decoder.container(keyedBy: Keys.self)
			keys = try day.decode(Int.self, forKey: .keys)
			errors = try day.decode(Int.self, forKey: .errors)
			time = try day.decode(Int.self, forKey: .time)
			produced = try day.decode(Int.self, forKey: .produced)
			replaced = try day.decode(Int.self, forKey: .replaced)
			let saved = try day.decodeIfPresent([Int].self, forKey: .saved) ?? self.saved
			guard saved.count == self.saved.count else { throw KeyboardDataError("a day with \(saved.count) helpers") }
			self.saved = saved
		}

		/// The numbers of an hour, in the order of the shared cases: they are many, and names would weigh more than they do.
		init(numbers: [Int]) throws {
			guard numbers.count == 5 + saved.count else { throw KeyboardDataError("an hour of \(numbers.count) numbers") }
			(keys, errors, time, produced, replaced) = (numbers[0], numbers[1], numbers[2], numbers[3], numbers[4])
			saved = Array(numbers[5...])
		}

		var numbers: [Int] { [keys, errors, time, produced, replaced] + saved }

		/// The characters the user did not have to type.
		public var gain: Int { max(0, produced - replaced) }

		static func + (one: Day, other: Day) -> Day {
			var sum = one
			sum.keys += other.keys
			sum.errors += other.errors
			sum.time += other.time
			sum.produced += other.produced
			sum.replaced += other.replaced
			sum.saved = zip(one.saved, other.saved).map(+)
			return sum
		}

		/// The words per minute, with the text the keyboard wrote by itself.
		public var speed: Double {
			Statistics.speed(characters: keys + gain, milliseconds: Double(time))
		}
	}

	/// The characters of a word: the canon of metrics.lua and metrics_wpm.js, which wpm_vectors.json holds.
	static let wordLength = Double(Tuning.Stats.wordLength)
	private static let minute = 60_000.0

	/// The words per minute; no time or no character gives 0.
	static func speed(characters: Int, milliseconds: Double, wordLength: Double = wordLength) -> Double {
		characters > 0 && milliseconds > 0 ? Double(characters) / wordLength / (milliseconds / minute) : 0
	}

	/// Each day by its date, « 2026-12-29 », as the user's calendar had it.
	public internal(set) var days: [String: Day] = [:]
	/// The same numbers for each hour of the last days, by the date then by the hour.
	public internal(set) var hours: [String: [Int: Day]] = [:]

	public init() {}

	private enum Keys: String, CodingKey { case days, hours }

	public init(from decoder: Decoder) throws {
		let file = try decoder.container(keyedBy: Keys.self)
		days = try file.decode([String: Day].self, forKey: .days)
		// An earlier version kept none.
		hours = try (file.decodeIfPresent([String: [Int: [Int]]].self, forKey: .hours) ?? [:]).mapValues { try $0.mapValues(Day.init(numbers:)) }
	}

	public func encode(to encoder: Encoder) throws {
		var file = encoder.container(keyedBy: Keys.self)
		try file.encode(days, forKey: .days)
		try file.encode(hours.mapValues { $0.mapValues(\.numbers) }, forKey: .hours)
	}

	/// The dates in the calendar of the computers, whatever that of the device.
	private static var calendar: Calendar {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = .current
		return calendar
	}

	static func name(of date: Date) -> String {
		let parts = calendar.dateComponents([.year, .month, .day], from: date)
		return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
	}

	/// When the day of a date begins and ends, and its name.
	static func bounds(of date: Date) -> (from: Date, to: Date, name: String) {
		let from = calendar.startOfDay(for: date)
		return (from, calendar.date(byAdding: .day, value: 1, to: from)!, name(of: date))
	}

	/// The first of some days, the last one being that of a date.
	private static func first(of count: Int, until date: Date) -> String {
		name(of: calendar.date(byAdding: .day, value: 1 - count, to: date)!)
	}

	/// What the last days add up to, today included.
	public func sum(days count: Int, until now: Date) -> Day {
		let first = Statistics.first(of: count, until: now)
		return days.filter { $0.key >= first }.values.reduce(Day(), +)
	}

	/// Erases the days older than the longest period shown, and the hours that no widget shows any more.
	mutating func keep(days count: Int, hoursOf hourly: Int, until now: Date) {
		let first = Statistics.first(of: count, until: now)
		days = days.filter { $0.key >= first }
		let firstHourly = Statistics.first(of: hourly, until: now)
		hours = hours.filter { $0.key >= firstHourly }
	}

	/// When the hour of a date began and ends, and its number in the day. One is counted twice the night the clocks go back.
	static func hour(of date: Date) -> (from: Date, to: Date, number: Int) {
		let hour = calendar.dateInterval(of: .hour, for: date)!
		return (hour.start, hour.end, calendar.component(.hour, from: date))
	}
}

/// What the page of the statistics shows, and the times that decide of a pause: both phones and the computers share them.
public struct StatisticsRules: Decodable, Sendable {
	public struct Period: Decodable, Sendable {
		public let days: Int
		public let name: String
	}

	struct Figure: Decodable, Sendable {
		enum Kind: String, Decodable { case speed, keys, errors, time }

		let id: Kind
		let name, unit, how: String
	}

	struct Timings: Decodable, Sendable {
		/// Above it a delay is a pause, not typing.
		let pause: Double
		/// What the speed of the moment looks back at, the least time it counts, and the silence that ends it.
		let window, least, idle: Double
	}

	/// One line of the page.
	public struct Line: Equatable, Sendable {
		public let name, value, how: String
	}

	public let periods: [Period]
	/// How much is kept for the widgets: the days hour by hour, the presses of the keys of a layout, and the copies.
	public struct Widgets: Decodable, Sendable {
		public let hoursDays, keysMost, clips, clipName: Int
	}

	public let widgets: Widgets
	let figures: [Figure]
	let timings: Timings

	public init(json: Data) throws { self = try JSONDecoder().decode(StatisticsRules.self, from: json) }

	/// How long the file remembers a day.
	var longest: Int { periods.map(\.days).max()! }

	/// The lines of a period.
	public func lines(_ day: Statistics.Day) -> [Line] {
		let french = Locale(identifier: "fr_FR")
		return figures.map { figure in
			let value: String
			switch figure.id {
			case .speed: value = "\(Int(day.speed.rounded()))"
			case .keys: value = day.keys.formatted(.number.locale(french))
			case .errors:
				let share = day.keys == 0 ? 0 : Double(day.errors) / Double(day.keys)
				value = "\(day.errors.formatted(.number.locale(french))) (\(Int((share * 100).rounded())) %)"
			case .time:
				let minutes = day.time / 60_000
				value = minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : minutes == 0 && day.time > 0 ? "< 1 min" : "\(minutes) min"
			}
			return Line(name: figure.name, value: value + figure.unit, how: figure.how)
		}
	}
}

/// Counts the keys while they are typed. It hears that a key was pressed and how many characters were written, never
/// which ones.
public final class TypingCounter {
	/// Some characters written at the same time.
	private struct Stamp {
		let time: Double
		var count: Int
	}

	private let rules: StatisticsRules
	private let clock: () -> Double
	public private(set) var statistics: Statistics
	/// Whether something was counted since it was read or written.
	public private(set) var hasChanged = false
	/// Whether the field may be counted: never one of a password, and only while the user wants it.
	public var listens = false {
		// The time spent there is not told by the next key either.
		didSet { if !listens { rest() } }
	}
	private var previous: Double?
	private var today: (from: Double, to: Double, name: String) = (0, 0, "")
	private var hour: (from: Double, to: Double, number: Int) = (0, 0, 0)
	/// The keys and the languages, only while a widget shows them.
	public var tally: Tally?
	private var stamps: [Stamp] = []
	private var lastWritten: Double?

	/// - Parameter clock: The milliseconds since 1970.
	public init(
		_ statistics: Statistics, rules: StatisticsRules, clock: @escaping () -> Double = { Date().timeIntervalSince1970 * 1000 }
	) {
		(self.statistics, self.rules, self.clock) = (statistics, rules, clock)
	}

	private func rest() {
		previous = nil
		stamps.removeAll(keepingCapacity: true)
		lastWritten = nil
	}

	/// Changes the numbers of the day of a time.
	private func count(_ now: Double, _ change: (inout Statistics.Day) -> Void) {
		if now < today.from || now >= today.to {
			let day = Statistics.bounds(of: Date(timeIntervalSince1970: now / 1000))
			today = (day.from.timeIntervalSince1970 * 1000, day.to.timeIntervalSince1970 * 1000, day.name)
		}
		if now < hour.from || now >= hour.to {
			let of = Statistics.hour(of: Date(timeIntervalSince1970: now / 1000))
			hour = (of.from.timeIntervalSince1970 * 1000, of.to.timeIntervalSince1970 * 1000, of.number)
		}
		change(&statistics.days[today.name, default: Statistics.Day()])
		change(&statistics.hours[today.name, default: [:]][hour.number, default: Statistics.Day()])
		hasChanged = true
	}

	/// A key was pressed that writes a character, or erases.
	func key(erases: Bool = false) {
		guard listens else { return }
		let now = clock()
		// A clock set back tells nothing of the time between two keys, and what was written « later » is of no moment.
		if let previous, now < previous { stamps.removeAll(keepingCapacity: true) }
		let delay = previous.map { max(0, now - $0) } ?? 0
		previous = now
		count(now) { day in
			day.keys += 1
			if erases { day.errors += 1 }
			if delay <= rules.timings.pause { day.time += Int(delay.rounded()) }
		}
		if !erases { record(1, now) }
	}

	/// The keyboard wrote characters by itself, in the place of others: those just typed, the key that asked for it included.
	/// - Parameter helper: What wrote them.
	func wrote(_ count: Int, over replaced: Int, by helper: Statistics.Helper) {
		guard listens, count > 0 || replaced > 0 else { return }
		let now = clock()
		self.count(now) { day in
			day.produced += count
			day.replaced += replaced
			day.saved[helper.rawValue] += count - replaced
		}
		var left = replaced
		while left > 0, let last = stamps.last {
			if last.count > left {
				stamps[stamps.count - 1].count -= left
				break
			}
			left -= last.count
			stamps.removeLast()
		}
		record(count, now)
	}

	/// Which key of which layout was pressed, for the widget that shows them.
	func pressed(_ code: String, of layout: String) { if listens { tally?.key(code, of: layout) } }

	/// A word was ended in a language.
	func ended(in language: () -> String?) {
		if listens, tally?.countsLanguages == true, let language = language() { tally?.language(language) }
	}

	private func record(_ count: Int, _ now: Double) {
		if count <= 0 { return }
		stamps.append(Stamp(time: now, count: count))
		lastWritten = now
		prune(now)
	}

	private func prune(_ now: Double) {
		let gone = stamps.prefix { now - $0.time > rules.timings.window }.count
		if gone > 0 { stamps.removeFirst(gone) }
	}

	/// How long the speed of the moment stands without a key, in seconds.
	public var idleSeconds: Double { rules.timings.idle / 1000 }

	/// The words per minute of the last seconds, 0 after a silence.
	public var speed: Int {
		let now = clock()
		prune(now)
		guard let lastWritten, now - lastWritten <= rules.timings.idle, let first = stamps.first else { return 0 }
		let characters = stamps.reduce(0) { $0 + $1.count }
		if characters <= 1 { return 0 }
		return Int((Statistics.speed(characters: characters, milliseconds: max(now - first.time, rules.timings.least)) + 0.5).rounded(.down))
	}

	/// What to write in the file, without the days too old to be shown.
	public func saved() -> Statistics {
		statistics.keep(days: rules.longest, hoursOf: rules.widgets.hoursDays, until: Date(timeIntervalSince1970: clock() / 1000))
		hasChanged = false
		return statistics
	}
}
