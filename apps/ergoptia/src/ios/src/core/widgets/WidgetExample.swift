// apps/ergoptia/src/ios/src/core/widgets/WidgetExample.swift

import Foundation

extension WidgetWorld {
	/// Of the hundred words of the example, those of each language.
	private static let exampleLanguages = ["fr": 71, "en": 22, "es": 7]
	private static let exampleKeys = 900
	private static let exampleLearned = 128

	/// Made-up numbers for the pictures shown before a widget is added: the same as on the other phone, and never those of
	/// a widget of the home screen.
	/// - Parameters:
	///   - note, clips: What stands for the texts of the user.
	public static func example(_ worn: Worn?, note: String, clips: [String], now: Date, catalog: WidgetCatalog) -> WidgetWorld {
		let example = catalog.example
		let today = DayNumber.of(Statistics.name(of: now))
		var statistics = Statistics()
		for back in 0..<example.days {
			let hours = example.hours.map { day($0 * example.pace[back % example.pace.count], back, example) }
			let name = DayNumber.name(today - back)
			statistics.days[name] = hours.reduce(Statistics.Day(), +)
			guard back < catalog.limits.hoursDays else { continue }
			statistics.hours[name] = Dictionary(uniqueKeysWithValues: hours.enumerated().filter { $1.keys > 0 }.map { ($0, $1) })
		}
		let keys = Dictionary(uniqueKeysWithValues: catalog.findOrder.enumerated().map { ($1, exampleKeys / ($0 + 1)) })
		return WidgetWorld(
			told: .fresh(statistics), worn: worn,
			given: Given(
				tally: Tally(keys: [worn?.layout.id ?? "": keys], languages: exampleLanguages, most: catalog.limits.keysMost),
				clips: clips.map { Given.Clip(name: $0, text: $0) }, emojis: [], learned: exampleLearned),
			note: note, now: now)
	}

	/// A day is faster as it is nearer, and an hour differs from its neighbor: a line has something to show.
	private static func day(_ share: Int, _ back: Int, _ example: WidgetCatalog.Example) -> Statistics.Day {
		var day = Statistics.Day()
		day.keys = example.keys * share
		day.errors = day.keys / 25
		day.produced = share
		day.replaced = share / 4
		day.saved = [share / 2, share / 6, share / 12]
		day.time = day.keys * (example.keyMs + back / 2 + example.slower * (share % 5) - example.slower * (back % 3))
		return day
	}
}
