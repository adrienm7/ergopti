// apps/ergoptia/src/ios/src/core/widgets/WidgetFace.swift

/// One widget at one size, being filled.
struct WidgetFace {
	typealias Block = WidgetPage.Block
	typealias Shown = WidgetFaces.Shown

	let faces: WidgetFaces
	let row: WidgetCatalog.Row
	let choice: WidgetChoice
	let size: WidgetSize
	/// What VoiceOver says, part by part.
	private(set) var spoken: [String] = []
	private(set) var link: WidgetLink
	private(set) var isSilent = false

	private static let week = 7
	private static let yearDays = 365
	/// How many keys the pictures of a small widget and the list of a large one show.
	private static let spokenKeys = 3

	init(_ faces: WidgetFaces, _ row: WidgetCatalog.Row, _ choice: WidgetChoice, _ size: WidgetSize) {
		(self.faces, self.row, self.choice, self.size) = (faces, row, choice, size)
		link = WidgetFace.opened(row, faces)
	}

	private var say: WidgetSay { faces.say }
	private var catalog: WidgetCatalog { faces.catalog }
	private var isWide: Bool { [.medium, .large, .extra].contains(size) }
	private var isTall: Bool { [.large, .extra].contains(size) }

	/// Where a touch of the whole widget leads.
	private static func opened(_ row: WidgetCatalog.Row, _ faces: WidgetFaces) -> WidgetLink {
		switch row.opens {
		case .tip: return .open(faces.tip.page)
		case .wear: return row.id == "next_theme" ? (faces.world.worn.map { .wear($0.nextTheme) } ?? .open("theme")) : .open(row.id == "themes" ? "theme" : "layouts")
		case .copy: return .open(row.id == "clips" ? "clipboard" : row.id)
		case .each: return .open("home")
		case .stats, .layouts, .exercise, .hotstrings, .note, .dictation, .keyboards, .words: return .open(row.opens.rawValue)
		}
	}

	// ======= Words =======

	private mutating func said(_ parts: String...) { spoken.append(contentsOf: parts) }

	private func head(_ about: String = "", icon: String? = nil, name: String? = nil) -> WidgetPage.Head {
		WidgetPage.Head(symbol: WidgetSign.of(icon ?? row.icon), name: name ?? say("name.\(row.id)"), about: faces.lastTold ?? about)
	}

	private func n(_ value: Int) -> String { say.number(value) }
	private func unit(_ name: String) -> String { say("unit.\(name)") }

	private func period(_ days: Int) -> String {
		days == WidgetFace.yearDays ? say("text.year") : say("text.days", ["count": n(days)])
	}

	/// A name has room for its letter alone where the bars are thin.
	private var dayWidth: WidgetSay.Width { size == .medium && !["goal", "accuracy"].contains(row.id) ? .short : .letter }

	private var weekdays: [String] { (0..<WidgetFace.week).map { say.weekday($0, weekStart: faces.weekStart, dayWidth) } }

	/// The names of the days that begin with one.
	private func lately(_ first: String) -> [String] {
		let first = DayNumber.of(first)
		return (0..<WidgetFace.week).map { say.weekday(DayNumber.column(first + $0, weekStart: 1), weekStart: 1, dayWidth) }
	}

	/// Each value of a list from 0 to 1, the largest being 1.
	private func scaled(_ values: [Int?], from least: Double = 0) -> [Double?] {
		let most = Double(max(1, values.compactMap { $0 }.max() ?? 1))
		return values.map { value in value.map { $0 <= 0 ? 0 : least + (1 - least) * Double($0) / most } }
	}

	/// Each value of a line from 0 to 1: it starts a little under the lowest, which would else lie on the ground.
	static func line(_ values: [Int?]) -> [Double?] {
		let known = values.compactMap { $0 }
		guard let low = known.min(), let high = known.max() else { return values.map { _ in nil } }
		let base = Double(low) - Double(max(1, high - low)) / 4
		return values.map { $0.map { (Double($0) - base) / (Double(high) - base) } }
	}

	// ======= States =======

	mutating func shown() -> Shown {
		let isCounted = !row.reads.isEmpty && row.reads.allSatisfy { [.days, .hours, .keys, .languages].contains($0) }
		if isCounted {
			if let silence = faces.silence(row, choice) { return silent(silence) }
			guard let answer = faces.figures?.answer(choice) else { return silent(.empty) }
			var shown = numbers(answer)
			if let lastTold = faces.lastTold {
				said(lastTold)
				if size == .small { shown.blocks.append(.text(lastTold, .small, .dim)) }
			}
			return shown
		}
		return thing()
	}

	/// Says why there is nothing, and what to do; never a zero.
	private mutating func silent(_ silence: WidgetFaces.Silence) -> Shown {
		isSilent = true
		let (title, hint) = (say(silence.texts.title), silence.texts.hint.map { say($0) } ?? "")
		said(title, hint)
		switch silence {
		case .off: link = .open("stats")
		case .apart, .never, .unopened: link = .open("home")
		default: break
		}
		let symbol = silence == .off ? WidgetSign.paused : silence == .apart || silence == .unreadable ? WidgetSign.warning : WidgetSign.of(row.icon)
		switch size {
		case .inline: return (nil, [.text(title, .line, .ink)])
		// A dash stands for a sentence too long for a circle; VoiceOver still says all of it.
		case .circle: return (nil, [.badge(symbol: symbol, name: WidgetFaces.dash, about: "", .dim)])
		case .bar: return (nil, [.badge(symbol: symbol, name: title, about: "", .dim)])
		default:
			let plain = WidgetPage.Head(symbol: symbol, name: say("name.\(row.id)"), about: "")
			return (plain, [.text(title, .title, .ink)] + (hint.isEmpty ? [] : [.text(hint, .line, .dim)]))
		}
	}

	// ======= Numbers =======

	private mutating func numbers(_ answer: Answer) -> Shown {
		switch answer {
		case .speedDay(let day): return speedDay(day)
		case .trend(let trend): return speedTrend(trend)
		case .goal(let goal): return self.goal(goal)
		case .streak(let row): return streak(row)
		case .best(let best): return bestSpeed(best)
		case .accuracy(let accuracy): return self.accuracy(accuracy)
		case .saved(let saved): return self.saved(saved)
		case .lastDays(let days): return lastDays(days)
		case .compare(let compared): return compare(compared)
		case .records(let records): return self.records(records)
		case .number(let number): return one(number)
		case .dashboard(let dashboard): return self.dashboard(dashboard)
		case .heat(let heat): return self.heat(heat)
		case .hands(let hands): return self.hands(hands)
		case .busiest(let busiest): return row.id == "hours" ? hours(busiest) : bestDay(busiest)
		case .year(let year): return self.year(year)
		case .ranked(let ranked): return self.ranked(ranked)
		}
	}

	/// A single number on the lock screen.
	private func alone(_ value: String, _ unit: String, _ about: String, icon: String? = nil) -> Shown {
		let symbol = WidgetSign.of(icon ?? row.icon)
		switch size {
		case .inline: return (nil, [.text("\(value) \(unit)", .line, .ink)])
		case .circle: return (nil, [.badge(symbol: symbol, name: value, about: unit, .warm)])
		default: return (nil, [.badge(symbol: symbol, name: "\(value) \(unit)", about: about, .warm)])
		}
	}

	private mutating func change(_ value: Int?, _ against: String) -> WidgetPage.Change? {
		guard let value else { return nil }
		let text = say.signed(value, isPercent: true)
		said("\(text) \(say(against))")
		return WidgetPage.Change(text: text, against: isWide ? say(against) : "", way: value.signum())
	}

	private mutating func speedDay(_ day: Answer.SpeedDay) -> Shown {
		let best = say("text.best_hour", ["hour": say.hour(day.best)])
		said("\(n(day.speed)) \(unit("wpm_long"))", best)
		let line = Block.line(
			WidgetFace.line(day.series), first: say.hour(day.from), last: day.series.count > 1 ? say.hour(day.from + day.series.count - 1) : "")
		if size == .inline { return alone(n(day.speed), unit("wpm"), "") }
		if size == .bar { return (nil, [.figure(value: n(day.speed), unit: unit("wpm"), nil), line]) }
		let change = change(day.change, "text.versus_yesterday")
		return (head(isWide ? best : "", name: isWide ? nil : say("text.today")), [.figure(value: n(day.speed), unit: unit("wpm"), change), line])
	}

	private mutating func speedTrend(_ trend: Answer.Trend) -> Shown {
		said(period(choice.period), "\(n(trend.speed)) \(unit("wpm_long"))")
		let change = change(trend.change, "text.versus_before")
		let isYear = choice.period == WidgetFace.yearDays
		let first = isYear ? say.date(faces.today - WidgetFace.yearDays + 31, "MMMyyyy") : say.date(faces.today - choice.period + 1, "dMMM")
		let last = isYear ? say.date(faces.today, "MMMyyyy") : say("text.today")
		let chart: [Block] = [
			.figure(value: n(trend.speed), unit: unit("wpm"), change), .line(WidgetFace.line(trend.series), first: first, last: last)
		]
		let title = isWide ? head(period(choice.period)) : head(name: period(choice.period))
		guard isTall else { return (title, chart) }
		let boxes = zip(catalog.periods, trend.periods).map { days, speed in
			let value = speed.map(n) ?? WidgetFaces.dash
			spoken.append("\(period(days)) : \(value)")
			return WidgetPage.Box(symbol: "", name: period(days), value: value, unit: unit("wpm"), note: "", way: 0)
		}
		return (title, size == .extra ? [.beside(chart, [.boxes(boxes, columns: 1)])] : chart + [.boxes(boxes, columns: boxes.count)])
	}

	private mutating func goal(_ goal: Answer.Goal) -> Shown {
		let of = say("text.of", ["goal": n(goal.goal)])
		let share = Double(goal.percent) / 100
		said("\(n(goal.words)) \(unit("words")) \(of)", say.percent(goal.percent))
		switch size {
		case .inline: return alone(n(goal.words), "\(unit("words")) \(of)", "")
		case .circle: return (nil, [.ring(share: share, value: say.percent(goal.percent), unit: "")])
		case .small: return (head(), [.ring(share: share, value: n(goal.words), unit: of)])
		default:
			let left = goal.left > 0 ? say("text.to_go", ["count": n(goal.left)]) : say.first("option.streak_goal")
			return (head(), [.beside(
				[.ring(share: share, value: say.percent(goal.percent), unit: "")],
				[.figure(value: n(goal.words), unit: of, nil), .text(left, .line, .dim), .week(goal.week, labels: weekdays, today: goal.today)])])
		}
	}

	private mutating func streak(_ streak: Answer.Streak) -> Shown {
		let record = say("text.record", ["value": n(streak.record)])
		said("\(n(streak.days)) \(unit("days"))", record)
		if size.isOnLockScreen { return alone(n(streak.days), unit("days"), record) }
		return (head(), [
			.figure(value: n(streak.days), unit: unit("days"), nil), .text(record, .small, .dim),
			.week(streak.week, labels: weekdays, today: streak.today)
		])
	}

	private mutating func bestSpeed(_ best: Answer.Best) -> Shown {
		let day = say.day(best.date)
		said("\(n(best.speed)) \(unit("wpm_long"))", day)
		if size.isOnLockScreen { return alone(n(best.speed), unit("wpm"), day) }
		return (head(), [.big(value: n(best.speed), unit: unit("wpm")), .text(day, .line, .ink)])
	}

	private mutating func accuracy(_ accuracy: Answer.Accuracy) -> Shown {
		let (value, of) = (say.percent(accuracy.accuracy), say("text.not_corrected"))
		said("\(value) \(of)", period(WidgetFace.week))
		if size == .inline { return alone(value, of, "") }
		if size == .circle { return (nil, [.ring(share: Double(accuracy.accuracy) / 100, value: value, unit: "")]) }
		let told: [Block] = [.figure(value: value, unit: "", nil), .text(of, .small, .dim)]
		guard isWide else { return (head(), told + [.gauge(Double(accuracy.accuracy) / 100)]) }
		let wrong = say("text.corrected", ["count": n(accuracy.erased)])
		said(wrong)
		// From just under the worst day: otherwise every bar would look the same, and the number says how high they are.
		let low = accuracy.series.compactMap { $0 }.min() ?? 0
		let bars = scaled(accuracy.series.map { $0.map { $0 - low + 1 } }, from: 0.35)
		return (head(period(WidgetFace.week)), [.beside(
			told + [.text(wrong, .small, .dim)], [.bars(bars, labels: lately(accuracy.first), now: accuracy.today)])])
	}

	private static let helpers = ["text.hotstrings", "text.completion", "text.corrections"]

	private mutating func saved(_ saved: Answer.Saved) -> Shown {
		let time = say("text.time_saved", ["count": n(saved.minutes)])
		said("\(n(saved.saved)) \(unit("keys"))", time, period(choice.period))
		if size.isOnLockScreen { return alone(n(saved.saved), unit("keys"), time) }
		let parts = zip(WidgetFace.helpers, saved.shares).map { WidgetPage.Part(name: say($0), value: say.percent($1), share: $1) }
		spoken += parts.filter { $0.share > 0 }.map { "\($0.name) \($0.value)" }
		var blocks: [Block] = [
			.figure(value: n(saved.saved), unit: unit("keys"), nil), .text(time, .line, .dim), .parts(parts, isNamed: isWide)
		]
		if !isWide, let most = parts.max(by: { $0.share < $1.share }), most.share > 0 { blocks.append(.text("\(most.name) \(most.value)", .small, .ink)) }
		return (head(isWide ? period(choice.period) : ""), blocks)
	}

	private mutating func lastDays(_ days: Answer.LastDays) -> Shown {
		let unit = unit(row.id == "words" ? "words" : "minutes")
		said("\(say("text.today")) : \(n(days.value)) \(unit)", "\(period(WidgetFace.week)) : \(n(days.total)) \(unit)")
		if size.isOnLockScreen { return alone(n(days.value), unit, say("name.\(row.id)")) }
		return (head(isWide ? "\(period(WidgetFace.week)) : \(n(days.total)) \(unit)" : ""), [
			.figure(value: n(days.value), unit: unit, nil), .bars(scaled(days.series), labels: lately(days.first), now: days.series.count - 1)
		])
	}

	private mutating func compare(_ compared: Answer.Compare) -> Shown {
		let lines = [(compared.speed, "text.speed"), (compared.words, "unit.words"), (compared.accuracy, "name.accuracy")]
		let boxes = lines.enumerated().map { at, line in
			let isShare = at == 2
			func text(_ value: Int?) -> String { value.map { isShare ? say.percent($0) : n($0) } ?? WidgetFaces.dash }
			let (now, before) = (text(line.0[0]), say("text.before", ["value": text(line.0[1])]))
			let name = say.first(line.1)
			spoken += ["\(name) : \(now)", before]
			let change = line.0[2]
			return WidgetPage.Box(
				symbol: "", name: name, value: now, unit: isWide ? before : "", note: change.map { say.signed($0, isPercent: !isShare) } ?? "",
				way: change?.signum() ?? 0)
		}
		return (isWide ? head() : head(name: period(WidgetFace.week)), [.boxes(boxes, columns: isWide ? boxes.count : 1)])
	}

	private mutating func records(_ records: Answer.Records) -> Shown {
		func box(_ icon: String, _ record: Answer.Record?, _ unit: String) -> WidgetPage.Box {
			WidgetPage.Box(
				symbol: WidgetSign.of(icon), name: "", value: record.map { n($0.value) } ?? WidgetFaces.dash, unit: unit,
				note: record.map { say.day($0.date) } ?? "", way: 0)
		}
		let boxes = [
			box("SPARK", records.speed, unit("wpm")), box("TYPE", records.words, say("text.in_a_day")),
			WidgetPage.Box(symbol: WidgetSign.of("BOLT"), name: "", value: n(records.streak), unit: say("name.streak"), note: "", way: 0)
		]
		for box in boxes { said("\(box.value) \(box.unit)", box.note) }
		return (head(), [.boxes(boxes, columns: isWide ? boxes.count : 1)])
	}

	/// What a number is, and its unit.
	private func metric(_ metric: WidgetChoice.Metric) -> (name: String, short: String, long: String) {
		switch metric {
		case .speed: return (say("text.speed"), unit("wpm"), unit("wpm_long"))
		case .words: return (say("name.words"), unit("words"), unit("words"))
		case .time: return (say("name.typing_time"), unit("minutes"), unit("minutes"))
		case .accuracy: return (say("name.accuracy"), "", "")
		case .saved: return (say("name.saved"), unit("keys"), unit("keys"))
		case .streak: return (say("name.streak"), unit("days"), unit("days"))
		}
	}

	private mutating func one(_ number: Answer.Number) -> Shown {
		let about = metric(choice.metric)
		let value = choice.metric == .accuracy ? say.percent(number.value) : n(number.value)
		said("\(about.name) : \(value) \(about.long)")
		if size == .circle { return (nil, [.big(value: value, unit: about.short)]) }
		if size.isOnLockScreen { return alone(value, about.short, about.name) }
		return (head(name: about.name), [.big(value: value, unit: about.long)])
	}

	private mutating func dashboard(_ dashboard: Answer.Dashboard) -> Shown {
		func box(_ icon: String, _ name: String, _ value: String, _ unit: String) -> WidgetPage.Box {
			WidgetPage.Box(symbol: WidgetSign.of(icon), name: isTall ? name : "", value: value, unit: unit, note: "", way: 0)
		}
		let (speed, exact) = (dashboard.speed.map(n) ?? WidgetFaces.dash, dashboard.accuracy.map(say.percent) ?? WidgetFaces.dash)
		let accuracy = say("name.accuracy")
		said(
			"\(speed) \(unit("wpm_long"))", "\(n(dashboard.words)) \(unit("words"))", "\(accuracy) : \(exact)",
			"\(n(dashboard.streak)) \(unit("days"))")
		let title = WidgetPage.Head(symbol: WidgetSign.of(row.icon), name: say("text.today"), about: say.date(faces.today, "EEEEdMMMM"))
		let first = [
			box("CHART", say("text.speed"), speed, unit("wpm")), box("TYPE", say("name.words"), n(dashboard.words), unit("words")),
			box("DONE", accuracy, exact, isTall ? "" : accuracy), box("BOLT", say("name.streak"), n(dashboard.streak), unit("days"))
		]
		guard isTall else { return (title, [.boxes(first, columns: first.count)]) }
		let more = [
			first[2], first[3], box("SPARK", say("name.saved"), n(dashboard.saved), unit("keys")),
			box("FLAG", say("name.goal"), say.percent(dashboard.percent), say("text.of", ["goal": n(dashboard.goal)]))
		]
		var typed: [Block] = [.figure(value: speed, unit: unit("wpm"), nil)]
		if let hours = faces.figures?.hoursOfToday() { typed.append(.line(WidgetFace.line(hours), first: "", last: "")) }
		let ring = Block.ring(share: Double(dashboard.percent) / 100, value: n(dashboard.words), unit: unit("words"))
		return (title, size == .extra
			? [.beside(typed + [ring], [.boxes(more, columns: 2)])] : [.beside(typed, [ring]), .boxes(more, columns: 2)])
	}

	// ======= Habits =======

	/// The three rows of letters of the layout in use, each key with its text and its color.
	private func keys(_ layout: Worn.Picture, _ cap: (String) -> WidgetPage.Cap) -> Block {
		let rows = catalog.keyRows.all.map { $0.filter { layout.keys[$0] != nil } }
		let starts = catalog.look.stagger
		return .keys(WidgetPage.Keys(
			rows: rows.map { $0.map(cap) }, starts: starts, width: zip(rows, starts).map { Double($0.count) + $1 }.max() ?? 1))
	}

	private mutating func heat(_ heat: Answer.Heat) -> Shown {
		guard let layout = faces.world.worn?.layout else { return silent(.unopened) }
		let picture = keys(layout) { .init(text: layout.text($0), heat: Double(heat.heat[$0] ?? 0) / 1000) }
		let top = heat.top.map { WidgetPage.Part(name: layout.text($0.code), value: say.permille($0.share), share: Int(($0.share + 5) / 10)) }
		spoken += top.prefix(WidgetFace.spokenKeys).map { "\($0.name) \($0.value)" }
		let boxes = top.map { WidgetPage.Box(symbol: "", name: "", value: $0.name, unit: "", note: $0.value, way: 0) }
		switch size {
		case .large: return (head(layout.name), [picture, .boxes(boxes, columns: 3)])
		case .extra: return (head(layout.name), [.beside([picture], [.boxes(boxes, columns: 2)])])
		default: return (head(layout.name), [picture])
		}
	}

	private mutating func hands(_ hands: Answer.Hands) -> Shown {
		let sides = zip(["text.left", "text.right"], hands.hands).map { WidgetPage.Part(name: say($0), value: say.percent($1), share: $1) }
		spoken += sides.map { "\($0.name) \($0.value)" }
		guard isWide else { return (head(), [.parts(sides, isNamed: true)]) }
		return (head(), [.hands(fingers: scaled(hands.fingers), values: hands.fingers.map(n), sides: sides)])
	}

	private mutating func hours(_ busiest: Answer.Busiest) -> Shown {
		let (hour, busy) = (say.hour(busiest.best), say("text.busiest"))
		let days = period(catalog.limits.hoursDays)
		said("\(busy) : \(hour)", days)
		// One hour in six or in twelve has its name.
		let step = isWide ? 6 : 12
		let labels = busiest.series.indices.map { $0.isMultiple(of: step) ? say.hour($0) : "" }
		return (head(isWide ? days : ""), [
			.figure(value: hour, unit: busy, nil), .bars(scaled(busiest.series), labels: labels, now: busiest.best)
		])
	}

	private mutating func bestDay(_ busiest: Answer.Busiest) -> Shown {
		let day = say.weekday(busiest.best, weekStart: faces.weekStart, .whole)
		let mean = say("text.average", ["count": n(busiest.series[busiest.best])])
		said(day, mean)
		return (head(), [
			.text(day, .title, .ink), .text(mean, .small, .dim), .bars(scaled(busiest.series), labels: weekdays, now: busiest.best)
		])
	}

	private mutating func year(_ year: Answer.Year) -> Shown {
		let weeks = isWide ? catalog.limits.weeks : catalog.limits.weeksShort
		let levels = year.levels.suffix(weeks * WidgetFace.week).map { $0.wholeNumberValue }
		let first = DayNumber.of(year.from) + year.levels.count - levels.count
		// Nobody knows of the days after the last one the keyboard told.
		var known = levels
		if case .old(_, let since) = faces.world.told {
			let last = DayNumber.of(Statistics.name(of: since)) - first
			for at in known.indices where at > last { known[at] = nil }
		}
		let typed = known.count { $0 ?? 0 > 0 }
		said("\(n(typed)) \(unit("days"))")
		let months = (0..<weeks).compactMap { week -> WidgetPage.Month? in
			let day = first + week * WidgetFace.week
			// The first whole week of each month.
			return DayNumber.parts(day).day > WidgetFace.week ? nil : .init(week: week, name: say.date(day, "MMM"))
		}
		let squares = Block.squares(known, months: months, less: isWide ? say("text.less") : "", more: isWide ? say("text.more") : "")
		return (head(isWide ? "\(n(typed)) \(unit("days"))" : ""), [squares])
	}

	private mutating func ranked(_ ranked: Answer.Ranked) -> Shown {
		var parts = zip(ranked.names, ranked.shares).map { WidgetPage.Part(name: say.language($0), value: say.percent($1), share: $1) }
		if ranked.rest > 0 { parts.append(.init(name: say("text.others"), value: say.percent(ranked.rest), share: ranked.rest)) }
		spoken += parts.map { "\($0.name) \($0.value)" }
		if size == .bar { return (nil, [.text("\(parts[0].name) \(parts[0].value)", .line, .ink), .parts(parts, isNamed: false)]) }
		return (head(), [size == .small ? .ranks(parts) : .parts(parts, isNamed: true)])
	}

	// ======= Things to learn and to touch =======

	private mutating func thing() -> Shown {
		switch row.id {
		case "tip": return tip()
		case "symbols": return copies(catalog.symbols)
		case "emojis":
			let mine = choice.emojis == .mine ? faces.world.given?.emojis ?? [] : []
			return copies((mine + catalog.usualEmojis.filter { !mine.contains($0) }))
		case "note": return note()
		case "clips": return clips()
		case "learned": return learned()
		case "shortcuts": return shortcuts()
		default: break
		}
		if case .apart = faces.world.told { return silent(.apart) }
		guard let worn = faces.world.worn else { return silent(.unopened) }
		switch row.id {
		case "layout": return picture(worn.layout)
		case "find_key": return find(worn.layout)
		case "exercise": return exercise(worn)
		case "hotstring": return hotstring(worn)
		case "themes": return themes(worn)
		case "layouts": return layouts(worn)
		case "next_theme": return nextTheme(worn)
		default: preconditionFailure("nothing fills \(row.id)")
		}
	}

	private mutating func picture(_ layout: Worn.Picture) -> Shown {
		said(layout.name)
		func keys(_ layer: WidgetChoice.Layer) -> Block { self.keys(layout) { .init(text: layout.text($0, layer), heat: 0) } }
		func name(_ layer: WidgetChoice.Layer) -> String { layer == .base ? say("option.layer_base") : layer == .shift ? "Shift" : "AltGr" }
		let title = WidgetPage.Head(symbol: WidgetSign.of(row.icon), name: layout.name, about: name(choice.layer))
		guard isTall else { return (title, [keys(choice.layer)]) }
		let other = choice.layer == .altgr ? WidgetChoice.Layer.shift : .altgr
		let second: [Block] = [.text(name(other), .small, .dim), keys(other)]
		return (title, size == .extra ? [.beside([.text(name(choice.layer), .small, .dim), keys(choice.layer)], second)] : [keys(choice.layer)] + second)
	}

	/// What a list gives today: one more each day, from its first.
	private func ofToday<Item>(_ list: [Item]) -> Item? { list.isEmpty ? nil : list[faces.today % list.count] }

	private mutating func find(_ layout: Worn.Picture) -> Shown {
		guard let code = ofToday(catalog.findOrder.filter(layout.letters.contains)) else { return silent(.empty) }
		let (ask, letter) = (say("text.where"), layout.text(code))
		said(ask, letter)
		let isWide = isWide
		let picture = keys(layout) { .init(text: isWide || $0 == code ? layout.text($0) : "", heat: $0 == code ? nil : 0) }
		let title = head(name: ask)
		return (title, isWide ? [.beside([.big(value: letter, unit: "")], [picture])] : [.text(letter, .huge, .ink), picture])
	}

	private mutating func tip() -> Shown {
		let tip = say("tip.\(faces.tip.id)")
		said(tip)
		return (head(), [.text(tip, .title, .ink)] + (isWide ? [.button(say("text.try"))] : []))
	}

	private mutating func exercise(_ worn: Worn) -> Shown {
		// A layout of another alphabet writes none of the words.
		guard let word = worn.layout.exercise(faces.today, catalog.limits.exerciseWords).first else { return silent(.empty) }
		let about = say("text.exercise", ["count": n(catalog.limits.exerciseWords)])
		said(about)
		if size == .bar { return (nil, [.badge(symbol: WidgetSign.of(row.icon), name: say("shortcut.exercise"), about: about, .accent)]) }
		return (head(), [.text(word, .huge, .ink), .text(about, .line, .dim), .button(say("text.try"))])
	}

	private mutating func hotstring(_ worn: Worn) -> Shown {
		guard let one = ofToday(worn.hotstrings) else { return silent(.empty) }
		// The space after the text is saved too.
		let less = say("text.instead", ["few": n(one.trigger.count), "many": n(one.text.count + 1)])
		said("\(one.trigger) → \(one.text)", less)
		if size == .bar { return (nil, [.text(one.trigger, .line, .ink), .text(one.text, .title, .accent)]) }
		return (head(isWide ? less : ""), [
			.key(one.trigger), .text(one.text, .huge, .accent)
		] + (isWide ? [] : [.text(less, .small, .dim)]))
	}

	/// How many tiles a size holds, and in how many columns.
	private func room(_ count: Int) -> (count: Int, columns: Int) {
		let (columns, rows) = size == .small ? (3, 3) : size == .medium ? (6, 2) : (6, 4)
		return (min(count, columns * rows), columns)
	}

	private mutating func copies(_ texts: [String]) -> Shown {
		let room = room(min(texts.count, catalog.limits.clips))
		let tiles = texts.prefix(room.count).map {
			WidgetPage.Tile(symbol: "", text: $0, spoken: $0, link: .copy($0), isOn: false, theme: nil)
		}
		return (nil, [.tiles(tiles, columns: room.columns)])
	}

	private mutating func clips() -> Shown {
		if case .apart = faces.world.told { return silent(.apart) }
		guard let clips = faces.world.given?.clips else { return silent(.never) }
		if clips.isEmpty { return silent(.noClips) }
		let most = size == .small ? 3 : size == .medium ? 4 : catalog.limits.clips
		let tiles = clips.prefix(most).map {
			WidgetPage.Tile(symbol: WidgetSign.copy, text: $0.name, spoken: $0.name, link: .copy($0.text), isOn: false, theme: nil)
		}
		return (head(), [.tiles(tiles, columns: size == .small || (size == .medium && tiles.count < 3) ? 1 : 2)])
	}

	private mutating func note() -> Shown {
		guard let note = faces.world.note, !note.isEmpty else { return silent(.noNote) }
		said(note)
		return (head(), [.text(note, .line, .ink)])
	}

	private mutating func learned() -> Shown {
		if case .apart = faces.world.told { return silent(.apart) }
		guard let count = faces.world.given?.learned else { return silent(.never) }
		said("\(n(count)) \(unit("words"))")
		return alone(n(count), unit("words"), say("name.\(row.id)"))
	}

	private mutating func shortcuts() -> Shown {
		// Dictation has no place of its own on iOS: the note takes it, where the microphone of iOS stands on its keyboard.
		let places = [("EDIT", say("name.note"), "note")] + catalog.shortcuts.map { id in
			(["clips": "CLIPS", "exercise": "GO", "settings": "SETTINGS"][id]!, say("shortcut.\(id)"), id == "clips" ? "clipboard" : id == "settings" ? "home" : id)
		}
		let tiles = places.map { WidgetPage.Tile(symbol: WidgetSign.of($0.0), text: $0.1, spoken: $0.1, link: .open($0.2), isOn: false, theme: nil) }
		return (nil, [.tiles(tiles, columns: 2)])
	}

	private mutating func themes(_ worn: Worn) -> Shown {
		let tiles = worn.themes.map { theme in
			let isOn = theme.id == worn.theme
			let name = say.theme(theme.id)
			if isOn { spoken.append(name) }
			return WidgetPage.Tile(
				symbol: isOn ? WidgetSign.done : "", text: name, spoken: name, link: .wear(theme.id), isOn: isOn,
				theme: .init(back: theme.tones.back, key: theme.tones.key, accent: theme.tones.accent, ink: theme.ink))
		}
		return (nil, [.tiles(tiles, columns: 4)])
	}

	private mutating func layouts(_ worn: Worn) -> Shown {
		let tiles = worn.layouts.map { layout in
			let isOn = layout.id == worn.layout.id
			if isOn { spoken.append(layout.name) }
			return WidgetPage.Tile(
				symbol: isOn ? WidgetSign.done : WidgetSign.of("KEYS"), text: layout.name, spoken: layout.name, link: .type(layout.id), isOn: isOn,
				theme: nil)
		}
		return (nil, [.tiles(tiles, columns: tiles.count > 1 ? 2 : 1)])
	}

	private mutating func nextTheme(_ worn: Worn) -> Shown {
		let isOurs = worn.themes.contains { $0.id == worn.theme }
		let name = isOurs ? say.theme(worn.theme) : say("option.color_system")
		said(name)
		return (nil, [.badge(symbol: WidgetSign.of(row.icon), name: size == .circle ? "" : say("name.\(row.id)"), about: size == .circle ? "" : name, .accent)])
	}
}

extension WidgetFaces {
	/// The tip of the day.
	var tip: WidgetCatalog.Tip { catalog.tips[today % catalog.tips.count] }
}
