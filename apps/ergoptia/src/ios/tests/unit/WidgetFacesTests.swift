// apps/ergoptia/src/ios/tests/unit/WidgetFacesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// What each widget shows and says, at every size, in both languages, whatever is known.
final class WidgetFacesTests: XCTestCase {
	private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 21))!

	private func say(_ language: String, country: String) throws -> WidgetSay {
		let file = Fixtures.out.appendingPathComponent("widgets/\(language).lproj/Widgets.strings")
		return try WidgetSay(strings: Data(contentsOf: file), locale: Locale(identifier: "\(language)_\(country)"))
	}

	private func worn(_ change: (inout Settings) -> Void = { _ in }) throws -> Worn {
		var settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		change(&settings)
		return Worn(
			settings, layout: { try? Fixtures.layout($0) },
			families: try Fixtures.families(), catalog: try Fixtures.widgets())
	}

	private func example() throws -> WidgetWorld {
		.example(try worn(), note: "Du pain", clips: ["Adresse", "Numéro"], now: now, catalog: try Fixtures.widgets())
	}

	private func faces(_ world: WidgetWorld, _ language: String = "en") throws -> WidgetFaces {
		WidgetFaces(world, say: try say(language, country: language == "fr" ? "FR" : "US"), catalog: try Fixtures.widgets())
	}

	/// Every text of a page.
	private func texts(_ blocks: [WidgetPage.Block]) -> [String] {
		blocks.flatMap { block -> [String] in
			switch block {
			case .text(let text, _, _), .key(let text), .button(let text): return [text]
			case .figure(let value, let unit, let change): return [value, unit, change?.text ?? "", change?.against ?? ""]
			case .big(let value, let unit), .ring(_, let value, let unit): return [value, unit]
			case .line(_, let first, let last): return [first, last]
			case .bars(_, let labels, _), .week(_, let labels, _): return labels
			case .gauge: return []
			case .parts(let parts, _), .ranks(let parts): return parts.flatMap { [$0.name, $0.value] }
			case .squares(_, let months, let less, let more): return months.map(\.name) + [less, more]
			case .keys(let keys): return keys.rows.flatMap { $0.map(\.text) }
			case .boxes(let boxes, _): return boxes.flatMap { [$0.name, $0.value, $0.unit, $0.note] }
			case .tiles(let tiles, _): return tiles.flatMap { [$0.text, $0.spoken] }
			case .badge(_, let name, let about, _): return [name, about]
			case .hands(_, let values, let sides): return values + sides.flatMap { [$0.name, $0.value] }
			case .beside(let left, let right): return texts(left) + texts(right)
			}
		}
	}

	private func texts(_ page: WidgetPage) -> [String] { texts(page.blocks) + [page.head?.name ?? "", page.head?.about ?? "", page.spoken] }

	/// Every widget of iOS at every size it has, with each choice that changes what it shows.
	private func each(_ catalog: WidgetCatalog, _ check: (WidgetChoice, WidgetSize) throws -> Void) rethrows {
		for row in catalog.rows {
			var choices = [WidgetChoice(row.id)]
			func more<Value>(_ option: String, _ values: [Value], _ path: WritableKeyPath<WidgetChoice, Value>) {
				guard row.options.contains(option) else { return }
				choices = choices.flatMap { choice in values.map { var one = choice; one[keyPath: path] = $0; return one } }
			}
			more("metric", WidgetChoice.Metric.allCases, \.metric)
			more("period", catalog.periods, \.period)
			more("streak", WidgetChoice.Row.allCases, \.streak)
			more("layer", WidgetChoice.Layer.allCases, \.layer)
			more("emojis", WidgetChoice.Emojis.allCases, \.emojis)
			for size in WidgetSize.all(row) { for choice in choices { try check(choice, size) } }
		}
	}

	private func everyWorld() throws -> [String: WidgetWorld] {
		let full = try example()
		let statistics = try XCTUnwrap(full.told.statistics)
		func changed(_ change: (inout WidgetWorld) -> Void) -> WidgetWorld { var world = full; change(&world); return world }
		return [
			"example": full,
			"apart": WidgetWorld(told: .apart, worn: nil, given: nil, note: nil, now: now),
			"off": changed { $0.told = .off },
			"never": WidgetWorld(told: .never, worn: full.worn, given: nil, note: nil, now: now),
			"erased": changed { $0.told = .erased },
			"unreadable": changed { $0.told = .unreadable },
			"nothing": changed { $0.told = .nothing },
			"one day": changed { $0.told = .fresh({ var few = Statistics(); few.days["2026-12-31"] = statistics.days["2026-12-31"]; return few }()) },
			"old": changed { $0.told = .old(statistics, since: self.now - 5 * 86_400) },
			"unopened": changed { $0.worn = nil }
		]
	}

	func testNoTextIsMissingWhateverIsKnown() throws {
		let catalog = try Fixtures.widgets()
		var pages = 0
		for (name, world) in try everyWorld() {
			for language in WidgetSay.languages {
				let faces = try faces(world, language)
				each(catalog) { choice, size in
					let page = faces.page(choice, size)
					pages += 1
					XCTAssertFalse(page.blocks.isEmpty, "\(name) \(choice) \(size)")
					if size.isOnLockScreen { XCTAssertNil(page.head) }
					for text in texts(page) {
						// A key may well write « { »: a name left between two of them is what is wrong.
						XCTAssertNil(text.range(of: "\\{[a-z]+\\}|nil|Optional", options: .regularExpression), "\(name) \(choice.widget) \(size): \(text)")
					}
					// The tiles of these say themselves one by one.
					if ["symbols", "emojis", "shortcuts", "clips"].contains(choice.widget) { return }
					XCTAssertGreaterThan(page.spoken.count, faces.say("name.\(choice.widget)").count, "\(name) \(choice.widget) \(size): \(page.spoken)")
				}
			}
		}
		XCTAssertGreaterThan(pages, 2000)
	}

	/// The numbers of iOS come late, or not at all: none is made up.
	func testNothingKnownIsNeverAZero() throws {
		let catalog = try Fixtures.widgets()
		for name in ["apart", "off", "never", "erased", "unreadable", "nothing"] {
			let faces = try faces(try XCTUnwrap(everyWorld()[name]))
			each(catalog) { choice, size in
				let row = catalog.row(choice.widget)
				guard !Set(row.reads).isDisjoint(with: [.days, .hours, .keys, .languages]) else { return }
				let page = faces.page(choice, size)
				XCTAssertFalse(texts(page).contains { $0.contains(where: \.isNumber) }, "\(name) \(choice.widget) \(size): \(texts(page))")
			}
		}
	}

	func testANumberOfAnEarlierDaySaysItsDay() throws {
		let faces = try faces(try XCTUnwrap(everyWorld()["old"]))
		for (widget, isShown) in [
			("speed_day", false), ("goal", false), ("words", false), ("number", false), ("dashboard", false), ("typing_time", false),
			("streak", false), ("speed_trend", true), ("records", true), ("year", true)
		] {
			let page = faces.page(WidgetChoice(widget), .medium)
			XCTAssertEqual(page.spoken.contains("Last numbers: December 26"), isShown, page.spoken)
			XCTAssertEqual(page.spoken.contains("Nothing received today"), !isShown, page.spoken)
		}
		// Since yesterday the row of days still goes on.
		var world = try example()
		world.told = .old(try XCTUnwrap(world.told.statistics), since: now - 86_400)
		XCTAssertFalse(try self.faces(world).page(WidgetChoice("streak"), .small).spoken.contains("Nothing received"))
	}

	func testTheKeysAreCountedOnlyOnceAWidgetShowsThem() throws {
		var world = try example()
		world.given = nil
		let page = try faces(world).page(WidgetChoice("keys_heat"), .medium)
		XCTAssertEqual(page.spoken, "Most used keys, Nothing to show yet, Counting starts when this widget is added.")
	}

	func testWhatIsSaid() throws {
		let (english, french) = (try faces(example()), try faces(example(), "fr"))
		let said: [(String, WidgetSize, String, String)] = [
			("goal", .small, "Goal of the day, 443 words of 500, 88%", "Objectif du jour, 443 mots sur 500, 88 %"),
			("languages", .small, "Languages, French 71%, English 22%, Spanish 7%", "Langues, Français 71 %, Anglais 22 %, Espagnol 7 %"),
			("speed_day", .bar, "Speed today, 61 words per minute, Best hour: 10 AM", "Vitesse du jour, 61 mots par minute, Meilleure heure : 10 h")
		]
		// The two systems the tests run on do not write the same narrow spaces.
		func plain(_ text: String) -> String { String(text.map { $0.isWhitespace ? " " : $0 }) }
		for (widget, size, inEnglish, inFrench) in said {
			XCTAssertEqual(plain(english.page(WidgetChoice(widget), size).spoken), inEnglish)
			XCTAssertEqual(plain(french.page(WidgetChoice(widget), size).spoken), inFrench)
		}
	}

	/// A world with these days alone, each by how long ago it was.
	private func typed(_ days: [Int: Statistics.Day], _ change: (inout WidgetWorld) -> Void = { _ in }) throws -> WidgetWorld {
		var world = try example()
		var statistics = Statistics()
		for (back, day) in days { statistics.days[Statistics.name(of: now - Double(back) * 86_400)] = day }
		world.told = .fresh(statistics)
		change(&world)
		return world
	}

	private func day(keys: Int = 1000, time: Int = 300_000) -> Statistics.Day {
		var day = Statistics.Day()
		(day.keys, day.time) = (keys, time)
		return day
	}

	/// Someone who comes back after weeks: what is of this week is not known, and the rest still is.
	func testAWeekWithoutTypingIsNoNumber() throws {
		let faces = try faces(typed([20: day(), 100: day()]))
		for widget in ["accuracy", "compare", "number", "speed_day"] {
			let page = faces.page(WidgetChoice(widget), .small)
			XCTAssertTrue(page.isSilent, widget)
			XCTAssertFalse(page.spoken.contains(where: \.isNumber), page.spoken)
		}
		var week = WidgetChoice("saved")
		week.period = 7
		XCTAssertTrue(faces.page(week, .small).isSilent)
		week = WidgetChoice("speed_trend")
		week.period = 7
		XCTAssertTrue(faces.page(week, .small).isSilent)
		XCTAssertTrue(faces.page(WidgetChoice("speed_trend"), .large).spoken.contains("7 days : –, 30 days : 40, One year : 40"))
		XCTAssertTrue(faces.page(WidgetChoice("dashboard"), .medium).spoken.contains("– words per minute"))
		XCTAssertTrue(try self.faces(typed([100: day()])).page(WidgetChoice("weekdays"), .small).isSilent)
	}

	/// Keys without a time have no speed: the texts say so, and the other numbers stay.
	func testKeysWithoutATimeHaveNoSpeed() throws {
		let faces = try faces(typed([0: day(time: 0), 8: day(time: 0)]))
		let compared = faces.page(WidgetChoice("compare"), .medium)
		XCTAssertTrue(compared.spoken.contains("Speed : –"), compared.spoken)
		let records = faces.page(WidgetChoice("records"), .medium)
		XCTAssertTrue(records.spoken.contains("– WPM"), records.spoken)
	}

	/// The first hour of a day is one point: one name stands under it.
	func testASingleHourHasOneName() throws {
		let world = try typed([0: day()]) { world in
			guard case .fresh(var statistics) = world.told else { return }
			statistics.hours["2026-12-31"] = [9: day()]
			world.told = .fresh(statistics)
		}
		guard case .line(let points, let first, let last)? = try faces(world).page(WidgetChoice("speed_day"), .small).blocks.last else {
			return XCTFail("no line")
		}
		XCTAssertEqual(points, [1])
		XCTAssertFalse(first.isEmpty)
		XCTAssertEqual(last, "")
	}

	/// In the middle of a month, the year also holds days of the same month a year ago, which have no place among twelve.
	func testAYearHasTwelveMonthsWheneverItEnds() throws {
		let catalog = try Fixtures.widgets()
		var statistics = Statistics()
		statistics.days = ["2025-12-20": day(), "2026-12-15": day()]
		var year = WidgetChoice("speed_trend")
		year.period = 365
		guard case .trend(let trend)? = Figures(statistics, today: "2026-12-15", weekStart: 1, catalog: catalog).answer(year) else {
			return XCTFail("no trend")
		}
		XCTAssertEqual(trend.series, [Int?](repeating: nil, count: 11) + [40])
	}

	func testAReachedGoalSaysSo() throws {
		var goal = WidgetChoice("goal")
		goal.goal = 100
		XCTAssertTrue(try texts(faces(example()).page(goal, .medium)).contains("The goal is reached"))
	}

	func testTheLanguagesBeyondTheFirstOnesAreTold() throws {
		var world = try example()
		world.given = Given(
			tally: Tally(keys: [:], languages: ["fr": 50, "en": 30, "es": 10, "de": 6, "zz": 4], most: 1000), clips: [], emojis: [], learned: 0)
		let faces = try faces(world)
		XCTAssertTrue(faces.page(WidgetChoice("languages"), .small).spoken.contains("Others 10%"))
		XCTAssertEqual(faces.page(WidgetChoice("clips"), .small).spoken, "Pinned clips, No pinned clip")
	}

	/// The keys are counted by layout: before the app was opened, nobody knows which one.
	func testTheKeysWaitForTheirLayout() throws {
		var world = try example()
		world.worn = nil
		for widget in ["keys_heat", "hands"] {
			XCTAssertTrue(try faces(world).page(WidgetChoice(widget), .medium).spoken.contains("Open the app once"), widget)
		}
	}

	/// A layout of another alphabet has none of the letters nor of the words, and every family may be off.
	func testWhatALayoutCannotTeachIsNotAsked() throws {
		var world = try example()
		let worn = try worn()
		let tones = worn.tones(.light, isDark: false)
		world.worn = Worn(
			typed: "own", layouts: [.init(id: "own", name: "Own", keys: [:], letters: [], words: [])], day: tones, night: tones, hasNight: false,
			light: tones, dark: tones, themes: worn.themes, theme: "custom", hotstrings: [])
		let faces = try faces(world)
		for widget in ["find_key", "exercise", "hotstring"] { XCTAssertTrue(faces.page(WidgetChoice(widget), .small).isSilent, widget) }
		XCTAssertEqual(world.worn?.exercise(now, catalog: try Fixtures.widgets()), [])
		XCTAssertEqual(world.worn?.layout.text("KeyA"), "")
		// From colors of one's own, the first theme comes next; and nothing calls them those of the phone.
		XCTAssertEqual(world.worn?.next, .wear(worn.themes[0].id))
		XCTAssertEqual(faces.page(WidgetChoice("next_theme"), .bar).spoken, "Next theme")
	}

	func testTheThemeOfThePhoneIsNamed() throws {
		var world = try example()
		world.worn = try worn { $0["theme"] = .text("system") }
		XCTAssertTrue(try faces(world).page(WidgetChoice("next_theme"), .bar).spoken.contains("like the phone"))
	}

	func testTheLayoutsUsedStandSideBySide() throws {
		var world = try example()
		world.worn = try worn { settings in for layout in ["azerty", "ergopti"] { settings.layout = layout } }
		guard case .tiles(let tiles, let columns)? = try faces(world).page(WidgetChoice("layouts"), .small).blocks.first else { return XCTFail("no tiles") }
		XCTAssertEqual(columns, 2)
		XCTAssertEqual(tiles.filter(\.isOn).map(\.link), [.type("ergopti")])
		XCTAssertEqual(tiles.count, 2)
	}

	/// Where a tile does its own work, the whole widget must not take the touch.
	func testOnlyTilesAreTouchedInside() throws {
		let faces = try faces(example())
		XCTAssertTrue(faces.page(WidgetChoice("symbols"), .small).isTouchedInside)
		XCTAssertFalse(faces.page(WidgetChoice("goal"), .small).isTouchedInside)
	}

	func testTheExampleNeedsNoSettings() throws {
		let world = WidgetWorld.example(nil, note: "", clips: [], now: now, catalog: try Fixtures.widgets())
		XCTAssertFalse(try faces(world).page(WidgetChoice("goal"), .small).isSilent)
	}

	/// The app says which widgets start a count when they are added.
	func testWhatCountsIsSaid() throws {
		XCTAssertEqual(Set(try Fixtures.widgets().rows.filter(\.isCounted).map(\.id)), ["keys_heat", "hands", "languages"])
	}

	func testTheMostUsedKeyKeepsItsLetterReadable() throws {
		let (worn, catalog) = (try worn(), try Fixtures.widgets())
		XCTAssertEqual(try faces(example()).look.marks.line, catalog.look.marks.line)
		XCTAssertGreaterThan(catalog.tinted.heat, catalog.tinted.tile)
		XCTAssertNil(try faces(WidgetWorld(told: .never, worn: nil, given: nil, note: nil, now: now)).tones(WidgetChoice("goal"), isDark: false))
		for theme in worn.themes {
			let own = try XCTUnwrap(worn.after(.wear(theme.id)))
			var world = try example()
			world.worn = own
			for color in WidgetChoice.Color.allCases {
				for isDark in [false, true] {
					var choice = WidgetChoice("keys_heat")
					choice.color = color
					let tones = try XCTUnwrap(faces(world).tones(choice, isDark: isDark))
					XCTAssertEqual(tones.heat(nil), tones.warm)
					XCTAssertEqual(tones.heat(0), tones.tile)
					for share in [0.1, 0.5, 1] {
						let fill = tones.heat(share)
						XCTAssertGreaterThanOrEqual(WidgetTones.on(fill).contrast(with: fill), 7, "\(theme.id) \(color) \(isDark) \(share)")
					}
				}
			}
		}
	}

	/// On a middle gray no text reaches the contrast wanted: it is written in the farthest color, and nothing shows through.
	func testOnAMiddleGrayTheFarthestColorIsTaken() throws {
		let gray = try XCTUnwrap(Tone(hex: "777777"))
		let theme = ThemeTones(top: gray, back: gray, key: gray, ink: gray, accent: gray)
		let tones = WidgetTones(theme, transparency: 100, catalog: try Fixtures.widgets())
		XCTAssertEqual([tones.ink, tones.dim, tones.accentText], [.black, .black, .black])
		XCTAssertEqual(tones.opacity, 100)
	}

	func testAColorOfItsOwnFollowsThePhoneOrNot() throws {
		let worn = try worn()
		let (light, dark) = (worn.tones(.light, isDark: true), worn.tones(.dark, isDark: false))
		XCTAssertNotEqual(light, dark)
		XCTAssertEqual([worn.tones(.system, isDark: false), worn.tones(.system, isDark: true)], [light, dark])
	}

	func testALineStartsUnderItsLowestValue() {
		XCTAssertEqual(WidgetFace.line([10, nil, 14]), [0.2, nil, 1])
		XCTAssertEqual(WidgetFace.line([7]), [1])
		XCTAssertEqual(WidgetFace.line([nil, nil]), [nil, nil])
	}

	func testAnAddressGivesBackItsTouch() {
		for link in [WidgetLink.open("stats"), .copy("é/🙂 {a}\n"), .wear("petrol"), .type("ergopti"), .copy("")] {
			XCTAssertEqual(WidgetLink(address: link.address), link)
		}
		for address in ["", "widget://open", "widget://open/7", "widget://open/zz", "widget://other/61", "http://open/61", "widget://open/61/62", "widget://copy/ff"] {
			XCTAssertNil(WidgetLink(address: address), address)
		}
	}

	func testTheLanguageAndTheWeekOfThePhone() throws {
		XCTAssertEqual(WidgetSay.language(["de-DE", "fr-CH"]), "fr")
		XCTAssertEqual(WidgetSay.language(["de-DE"]), "en")
		XCTAssertEqual(WidgetSay.weekStart(Locale(identifier: "fr_FR")), 1)
		XCTAssertEqual(WidgetSay.weekStart(Locale(identifier: "en_US")), 7)
		let (french, english) = (try say("fr", country: "FR"), try say("en", country: "US"))
		XCTAssertEqual(french.weekday(0, weekStart: 1, .whole), "Lundi")
		XCTAssertEqual(english.weekday(0, weekStart: 7, .short), "Sun")
		XCTAssertEqual(french.hour(15).replacingOccurrences(of: "\u{202f}", with: " ").replacingOccurrences(of: "\u{a0}", with: " "), "15 h")
		XCTAssertEqual(english.hour(15).replacingOccurrences(of: "\u{202f}", with: " "), "3 PM")
		XCTAssertEqual(french.day("2026-01-02"), "2 janvier")
		XCTAssertEqual(english.signed(-12, isPercent: true), "−12%")
		XCTAssertEqual(try say("en", country: "GB").hour(15), "15:00", "a number alone is no hour")
		XCTAssertEqual(english.language("zzz"), "Zzz", "a language nobody has a name for")
		XCTAssertThrowsError(try WidgetSay(strings: Data("(1)".utf8), locale: Locale(identifier: "en")))
	}
}
