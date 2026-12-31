// apps/ergoptia/src/ios/src/core/widgets/Figures.swift

import Foundation

/// The numbers a widget shows, by the rules of widgets.md: the cases of widget_vectors.json hold them to the other phone.
/// What is not known is nil, never a zero.
public struct Figures: Sendable {
	private typealias Day = Statistics.Day

	private let catalog: WidgetCatalog
	/// Today in days since 1970, and the first day of the week of the country, 1 for Monday.
	let today, weekStart: Int
	/// The last days, today first; nil where nothing was typed.
	private var days: [Day?]
	/// The hours of the last days, today first.
	private var hours: [[Int: Day]]
	private let keys, languages: [String: Int]

	/// - Parameters:
	///   - today: « 2026-12-31 ».
	///   - keys: The totals of the keys of the layout in use.
	public init(
		_ statistics: Statistics, today: String, weekStart: Int, keys: [String: Int] = [:], languages: [String: Int] = [:], catalog: WidgetCatalog
	) {
		(self.today, self.weekStart, self.keys, self.languages, self.catalog) = (DayNumber.of(today), weekStart, keys, languages, catalog)
		days = [Day?](repeating: nil, count: catalog.limits.yearDays)
		hours = [[Int: Day]](repeating: [:], count: catalog.limits.hoursDays)
		for (name, day) in statistics.days {
			let back = self.today - DayNumber.of(name)
			if days.indices.contains(back) { days[back] = day }
		}
		for (name, all) in statistics.hours {
			let back = self.today - DayNumber.of(name)
			if hours.indices.contains(back) { hours[back] = all }
		}
	}

	// ======= Numbers =======

	/// Rounds, a half going up.
	static func half(_ value: Double) -> Int { Int((value + 0.5).rounded(.down)) }

	private func back(_ count: Int) -> Day { days.indices.contains(count) ? days[count] ?? Day() : Day() }

	private func sum(_ count: Int, after skipped: Int = 0) -> Day { (skipped..<skipped + count).map(back).reduce(Day(), +) }

	private func speed(_ day: Day) -> Int? { day.speed > 0 ? Figures.half(day.speed) : nil }

	/// The speed of a day typed long enough to have one.
	private func usable(_ day: Day) -> Int? { day.time >= catalog.limits.dayLeastMs ? speed(day) : nil }

	private func words(_ day: Day) -> Int {
		Figures.half(Double(max(0, day.keys - 2 * day.errors + day.produced - day.replaced)) / Statistics.wordLength)
	}

	private func accuracy(_ day: Day) -> Int? { day.keys == 0 ? nil : 100 - Figures.half(100 * Double(day.errors) / Double(day.keys)) }

	private func minutes(_ milliseconds: Int) -> Int { milliseconds / 60_000 }

	private func change(_ now: Int?, _ before: Int?) -> Int? {
		guard let now, let before, before != 0 else { return nil }
		return Figures.half(100 * Double(now - before) / Double(before))
	}

	/// Whole percents that add up to 100: the largest remainders take what the rounding leaves.
	static func shares(_ values: [Int]) -> [Int] {
		let all = values.reduce(0, +)
		guard all > 0 else { return values.map { _ in 0 } }
		var shares = values.map { $0 * 100 / all }
		let order = values.indices.sorted { (-(values[$0] * 100 % all), $0) < (-(values[$1] * 100 % all), $1) }
		for at in order.prefix(100 - shares.reduce(0, +)) { shares[at] += 1 }
		return shares
	}

	private func isReached(_ back: Int, _ goal: Int?) -> Bool {
		let day = self.back(back)
		return goal.map { words(day) >= $0 } ?? (day.keys > 0)
	}

	/// The days in a row until today, and the most of the year. A day that has just begun breaks nothing.
	private func streak(_ goal: Int?) -> (now: Int, most: Int) {
		let first = isReached(0, goal) ? 0 : 1
		let now = (first..<catalog.limits.yearDays).prefix { isReached($0, goal) }.count
		var (most, run) = (0, 0)
		for back in 0..<catalog.limits.yearDays {
			run = isReached(back, goal) ? run + 1 : 0
			most = max(most, run)
		}
		return (now, most)
	}

	/// The days of this week, nil for those to come.
	private func week(_ goal: Int?) -> [Bool?] {
		let now = column(today)
		return (0..<DayNumber.week).map { $0 > now ? nil : isReached(now - $0, goal) }
	}

	/// The place of a day in the week of the country.
	func column(_ day: Int) -> Int { DayNumber.column(day, weekStart: weekStart) }

	/// The best day, the first of two equal ones, or nil.
	private func best(_ value: (Day) -> Int?) -> Answer.Record? {
		var best: Answer.Record?
		for back in (0..<catalog.limits.yearDays).reversed() {
			guard let value = value(self.back(back)), value > best?.value ?? 0 else { continue }
			best = Answer.Record(value: value, date: DayNumber.name(today - back))
		}
		return best
	}

	/// The place of the largest, the first of two equal ones.
	private func place(ofMost values: [Int]) -> Int { values.firstIndex(of: values.max()!)! }

	/// The names of a total, the largest first, two equal ones by name.
	private func order(_ totals: [String: Int]) -> [String] { totals.sorted { (-$0.value, $0.key) < (-$1.value, $1.key) }.map(\.key) }

	/// The last seven days, the oldest first.
	private var lately: [Day] { (0..<DayNumber.week).reversed().map(back) }

	// ======= Widgets =======

	/// What a widget of numbers shows, or nil when there is nothing yet.
	func answer(_ choice: WidgetChoice) -> Answer? {
		switch choice.widget {
		case "keys_heat": return heat()
		case "hands": return hands()
		case "hours": return busy()
		case "languages": return ranked(languages, most: catalog.limits.languages)
		default: return days.contains { $0.map { $0.keys > 0 } ?? false } ? typed(choice) : nil
		}
	}

	private func typed(_ choice: WidgetChoice) -> Answer? {
		let now = back(0)
		switch choice.widget {
		case "speed_day": return hourly(now)
		case "speed_trend": return trend(choice.period)
		case "goal":
			let words = words(now)
			return .goal(.init(
				words: words, goal: choice.goal, percent: 100 * words / choice.goal, left: max(0, choice.goal - words), week: week(choice.goal),
				today: column(today)))
		case "streak":
			let goal = choice.streak == .goal ? choice.goal : nil
			let row = streak(goal)
			return .streak(.init(days: row.now, record: row.most, week: week(goal), today: column(today)))
		case "best_speed": return best(usable).map { .best(.init(speed: $0.value, date: $0.date)) }
		case "accuracy":
			let week = sum(DayNumber.week)
			guard let share = accuracy(week) else { return nil }
			return .accuracy(.init(accuracy: share, erased: week.errors, series: lately.map(accuracy), today: DayNumber.week - 1, first: firstLately))
		case "saved":
			let period = sum(choice.period)
			guard period.keys > 0 else { return nil }
			let parts = period.saved.map { max(0, $0) }
			return .saved(.init(
				saved: period.gain, minutes: minutes(period.time * period.gain / period.keys), parts: parts, shares: Figures.shares(parts)))
		case "words": return lastDays(lately.map(words))
		case "typing_time": return lastDays(lately.map { minutes($0.time) })
		case "compare": return compared()
		case "records": return .records(.init(speed: best(usable), words: best(words), streak: streak(nil).most))
		case "number": return metric(choice.metric, now).map { .number(.init(metric: choice.metric.rawValue, value: $0)) }
		case "dashboard":
			let words = words(now)
			return .dashboard(.init(
				speed: speed(now), words: words, percent: 100 * words / choice.goal, goal: choice.goal, accuracy: accuracy(now),
				streak: streak(nil).now, saved: now.gain))
		case "weekdays": return weekdays()
		case "year": return squares(choice.goal)
		default: preconditionFailure("\(choice.widget) shows no number")
		}
	}

	private var firstLately: String { DayNumber.name(today - DayNumber.week + 1) }

	private func lastDays(_ series: [Int]) -> Answer {
		.lastDays(.init(value: series.last!, series: series, first: firstLately, total: series.reduce(0, +)))
	}

	private func compared() -> Answer? {
		let (now, before) = (sum(DayNumber.week), sum(DayNumber.week, after: DayNumber.week))
		guard let exact = accuracy(now), let exactBefore = accuracy(before) else { return nil }
		let (fast, fastBefore) = (speed(now), speed(before))
		return .compare(.init(
			speed: [fast, fastBefore, change(fast, fastBefore)], words: [words(now), words(before), change(words(now), words(before))],
			accuracy: [exact, exactBefore, exact - exactBefore]))
	}

	private func metric(_ metric: WidgetChoice.Metric, _ day: Day) -> Int? {
		switch metric {
		case .speed: return speed(day)
		case .words: return words(day)
		case .time: return minutes(day.time)
		case .accuracy: return accuracy(day)
		case .saved: return day.gain
		case .streak: return streak(nil).now
		}
	}

	/// The hours of today that have a speed, or nil.
	private func hourly(_ now: Day) -> Answer? {
		let known = hours[0].filter { $0.value.time >= catalog.limits.hourLeastMs }.compactMapValues(speed)
		guard let speed = speed(now), let from = known.keys.min(), let to = known.keys.max() else { return nil }
		let best = known.sorted { ($0.value, -$0.key) > ($1.value, -$1.key) }[0].key
		return .speedDay(.init(
			speed: speed, change: change(speed, self.speed(back(1))), from: from, series: (from...to).map { known[$0] }, best: best))
	}

	/// Today by hour for the widgets that show it beside other numbers.
	func hoursOfToday() -> [Int?]? {
		guard case .speedDay(let day) = hourly(back(0)) else { return nil }
		return day.series
	}

	private func trend(_ period: Int) -> Answer? {
		guard let now = speed(sum(period)) else { return nil }
		let isYear = period == catalog.limits.yearDays
		let series: [Int?]
		if isYear {
			let current = DayNumber.parts(today)
			var months = [Day](repeating: Day(), count: DayNumber.months)
			for back in 0..<catalog.limits.yearDays {
				let day = DayNumber.parts(today - back)
				let month = DayNumber.months - 1 - ((current.year - day.year) * DayNumber.months + current.month - day.month)
				if month < 0 { break }
				months[month] = months[month] + self.back(back)
			}
			series = months.map(usable)
		} else {
			series = (0..<period).reversed().map { usable(back($0)) }
		}
		guard series.contains(where: { $0 != nil }) else { return nil }
		return .trend(.init(
			speed: now, change: isYear ? nil : change(now, speed(sum(period, after: period))), series: series,
			periods: catalog.periods.map { speed(sum($0)) }))
	}

	private func heat() -> Answer? {
		let all = keys.values.reduce(0, +)
		guard all > 0 else { return nil }
		let order = order(keys)
		let most = Double(keys[order[0]]!)
		return .heat(.init(
			heat: keys.mapValues { Figures.half(1000 * Double($0) / most) },
			top: order.prefix(catalog.limits.topKeys).map { .init(code: $0, share: Figures.half(1000 * Double(keys[$0]!) / Double(all))) }))
	}

	private func hands() -> Answer? {
		var fingers = catalog.fingers.map { _ in 0 }
		for (code, count) in keys {
			if let finger = catalog.fingering[code].flatMap(catalog.fingers.firstIndex) { fingers[finger] += count }
		}
		let half = fingers.count / 2
		let hands = [fingers[..<half].reduce(0, +), fingers[half...].reduce(0, +)]
		guard hands != [0, 0] else { return nil }
		return .hands(.init(hands: Figures.shares(hands), fingers: Figures.shares(fingers)))
	}

	private func busy() -> Answer? {
		let times = (0..<DayNumber.hours).map { hour in hours.reduce(0) { $0 + ($1[hour]?.time ?? 0) } }
		let best = place(ofMost: times)
		guard times[best] > 0 else { return nil }
		return .busiest(.init(best: best, series: times.map { Figures.half(1000 * Double($0) / Double(times[best])) }))
	}

	private func weekdays() -> Answer? {
		var each = [[Int]](repeating: [], count: DayNumber.week)
		for back in 0..<catalog.limits.weekdaysDays where self.back(back).keys > 0 { each[column(today - back)].append(words(self.back(back))) }
		guard each.contains(where: { !$0.isEmpty }) else { return nil }
		let means = each.map { $0.isEmpty ? 0 : Figures.half(Double($0.reduce(0, +)) / Double($0.count)) }
		return .busiest(.init(best: place(ofMost: means), series: means))
	}

	private func squares(_ goal: Int) -> Answer {
		let cells = DayNumber.week * catalog.limits.weeks
		let start = today - column(today) - cells + DayNumber.week
		var (levels, typed) = ("", 0)
		for cell in 0..<cells {
			let back = today - start - cell
			if !days.indices.contains(back) { levels += "."; continue }
			let day = self.back(back)
			if day.keys == 0 { levels += "0"; continue }
			levels += "\(1 + min(3, 3 * words(day) / goal))"
			typed += 1
		}
		return .year(.init(days: typed, from: DayNumber.name(start), levels: levels))
	}

	private func ranked(_ totals: [String: Int], most: Int) -> Answer? {
		guard totals.values.reduce(0, +) > 0 else { return nil }
		let order = order(totals)
		let shown = order.prefix(most)
		let shares = Figures.shares(shown.map { totals[$0]! } + [order.dropFirst(most).reduce(0) { $0 + totals[$1]! }])
		return .ranked(.init(names: Array(shown), shares: shares.dropLast(), rest: shares.last!))
	}
}

/// The days since 1 January 1970, and what they are in the calendar of the statistics.
enum DayNumber {
	private static let calendar: Calendar = {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "UTC")!
		return calendar
	}()

	/// The days of a week, the hours of a day and the months of a year.
	static let week = calendar.maximumRange(of: .weekday)!.count
	static let hours = calendar.maximumRange(of: .hour)!.count
	static let months = calendar.maximumRange(of: .month)!.count
	/// In seconds.
	static let day = calendar.dateInterval(of: .day, for: Date(timeIntervalSince1970: 0))!.duration

	/// Noon of a day, for what writes dates in the zone of its calendar.
	static func date(_ number: Int) -> Date { Date(timeIntervalSince1970: (Double(number) + 0.5) * day) }

	/// - Parameter name: « 2026-12-31 ».
	static func of(_ name: String) -> Int {
		let parts = name.split(separator: "-").compactMap { Int($0) }
		guard parts.count == 3, let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else {
			preconditionFailure("no date \(name)")
		}
		return Int(date.timeIntervalSince1970 / day)
	}

	static func parts(_ number: Int) -> (year: Int, month: Int, day: Int) {
		let parts = calendar.dateComponents([.year, .month, .day], from: date(number))
		return (parts.year!, parts.month!, parts.day!)
	}

	static func name(_ number: Int) -> String {
		let (year, month, day) = parts(number)
		return String(format: "%04d-%02d-%02d", year, month, day)
	}

	/// The place of a day in a week.
	/// - Parameter weekStart: 1 for Monday.
	static func column(_ number: Int, weekStart: Int) -> Int {
		// The 1st of January 1970 was a Thursday.
		let fromMonday = ((number + 3) % week + week) % week
		return (fromMonday + 1 - weekStart + week) % week
	}
}
