// apps/ergoptia/src/ios/src/core/widgets/WidgetCatalog.swift

import Foundation

/// The widgets as both phones share them (widgets.json), with the places of the keys that make-resources.mjs adds.
public struct WidgetCatalog: Decodable, Sendable {
	/// What a widget needs to say something.
	enum Read: String, Decodable, Sendable {
		case days, hours, keys, languages, apps, layout, hotstrings, emojis, clips, note, themes, layouts, learned
	}

	/// Where a touch leads.
	enum Opens: String, Decodable, Sendable {
		case stats, layouts, tip, exercise, hotstrings, copy, note, wear, each, dictation, keyboards, words
	}

	public struct Row: Decodable, Identifiable, Sendable {
		public let id: String
		public let group, icon: String
		let sizes: [String]
		let reads: [Read]
		/// What is counted only once such a widget was added, or an empty text.
		let counts: String
		/// Whether it shows what the user wrote: it hides while the phone is locked.
		public let `private`: Bool
		/// Whether what it shows is counted only while such a widget is there.
		public var isCounted: Bool { !counts.isEmpty }
		let options: [String]
		let opens: Opens
		let platforms: [String]
	}

	struct Limits: Decodable, Sendable {
		let hoursDays, hourLeastMs, dayLeastMs, weekdaysDays, months, weeks, weeksShort, topKeys, languages: Int
		let keysMost, exerciseWords, clips, clipName, layouts, spokenKeys, yearDays, askSeconds, askDays: Int
	}

	struct Tones: Decodable, Sendable {
		let top, topLight, dim, tile, track, heat, heatStep: Double
		let series, levels: [Double]
		let opacityStep, shades: Int
		let tinted: Tinted
	}

	/// The measures both phones draw by, in points here.
	public struct Look: Decodable, Sendable {
		public let corner, gap, margin, textSmall, textLabel, fade: Double
		let stagger: [Double]
		public let marks: Marks
	}
	/// How opaque each part is where iOS takes the colors away.
	public struct Tinted: Decodable, Sendable {
		/// The most used key keeps its letter readable (`heat`).
		public let tile, track, heat: Double
		public let series, levels: [Double]
	}
	/// The measures of the marks of the charts.
	public struct Marks: Decodable, Sendable {
		public let line, dot, least, gap, tick, keyGap, keyWidest: CGFloat
	}

	/// The made-up typing of the pictures shown before anything is typed.
	struct Example: Decodable, Sendable {
		let days, keys, keyMs, slower, mostKey, learned: Int
		let hours, pace: [Int]
	}

	struct Tip: Decodable, Sendable {
		let id, page: String
		let platforms: [String]
	}

	struct Hotstring: Codable, Equatable, Sendable {
		let family, trigger, text: String
	}

	/// The keys of the three rows of letters.
	struct Rows: Decodable, Sendable {
		let upper, home, lower: [String]
		var all: [[String]] { [upper, home, lower] }
	}

	private struct Choices: Decodable {
		let period: [Int]
	}

	private enum Keys: String, CodingKey {
		case widgets, groups, options, limits, tones, look, fingers, example, themes, symbols, shortcuts, findOrder, tips, hotstrings, ofToday, howTo, savedTexts
		case fingering, rows, usualEmojis, practice, warm
	}

	/// Those iOS can have.
	public let rows: [Row]
	public let groups: [String]
	let periods: [Int]
	let limits: Limits
	let tones: Tones
	public var tinted: Tinted { tones.tinted }
	public let look: Look
	/// The names of the three ways to save keys.
	let savedTexts: [String]
	let fingers, themes, symbols, shortcuts, findOrder: [String]
	let example: Example
	let tips: [Tip]
	let hotstrings: [Hotstring]
	/// The widgets that say something of today, which nobody knows before the keyboard closes that day.
	let ofToday: Set<String>
	/// What the page of the app explains, by the names of its texts.
	public let howTo: [String]
	/// The finger of each key, by the usual typing with ten.
	let fingering: [String: String]
	let keyRows: Rows
	/// What the page of emojis offers before the user has habits.
	let usualEmojis: [String]
	/// The words of the exercises, in the order they are given.
	let practice: [String]
	/// What stands out among the marks of a chart.
	let warm: Tone

	public init(json: Data) throws { self = try JSONDecoder().decode(WidgetCatalog.self, from: json) }

	public init(from decoder: Decoder) throws {
		let file = try decoder.container(keyedBy: Keys.self)
		rows = try file.decode([Row].self, forKey: .widgets).filter { $0.platforms.contains("ios") }
		groups = try file.decode([String].self, forKey: .groups)
		periods = try file.decode(Choices.self, forKey: .options).period
		limits = try file.decode(Limits.self, forKey: .limits)
		tones = try file.decode(Tones.self, forKey: .tones)
		look = try file.decode(Look.self, forKey: .look)
		savedTexts = try file.decode([String].self, forKey: .savedTexts)
		fingers = try file.decode([String].self, forKey: .fingers)
		themes = try file.decode([String].self, forKey: .themes)
		symbols = try file.decode([String].self, forKey: .symbols)
		shortcuts = try file.decode([String].self, forKey: .shortcuts).filter { [rows] id in
			// A shortcut to a widget that iOS cannot have leads nowhere either.
			id != "dictation" || rows.contains { $0.id == id }
		}
		findOrder = try file.decode([String].self, forKey: .findOrder)
		example = try file.decode(Example.self, forKey: .example)
		tips = try file.decode([Tip].self, forKey: .tips).filter { $0.platforms.contains("ios") }
		hotstrings = try file.decode([Hotstring].self, forKey: .hotstrings)
		ofToday = try file.decode(Set<String>.self, forKey: .ofToday)
		howTo = try file.decode([String].self, forKey: .howTo)
		fingering = try file.decode([String: String].self, forKey: .fingering)
		keyRows = try file.decode(Rows.self, forKey: .rows)
		usualEmojis = try file.decode([String].self, forKey: .usualEmojis)
		practice = try file.decode([String].self, forKey: .practice)
		warm = try file.decode(Tone.self, forKey: .warm)
	}

	/// A widget by its name; one the catalog lacks is a mistake of the code.
	public func row(_ id: String) -> Row {
		guard let row = rows.first(where: { $0.id == id }) else { preconditionFailure("no widget \(id)") }
		return row
	}

	/// What must be counted for these widgets.
	public func counted(for ids: Set<String>) -> Set<Tally.Kind> {
		Set(rows.filter { ids.contains($0.id) }.compactMap { Tally.Kind(rawValue: $0.counts) })
	}
}
