// apps/ergoptia/src/ios/src/core/widgets/WidgetFaces.swift

import Foundation

/// All that the widgets read, each part nil when it is not there.
public struct WidgetWorld: Sendable {
	public var told: Told
	public var worn: Worn?
	public var given: Given?
	/// The note of the user, written in the app.
	public var note: String?
	public var now: Date

	public init(told: Told, worn: Worn?, given: Given?, note: String?, now: Date) {
		(self.told, self.worn, self.given, self.note, self.now) = (told, worn, given, note, now)
	}
}

/// Turns what is known into what each widget shows.
public struct WidgetFaces: Sendable {
	typealias Block = WidgetPage.Block
	typealias Shown = (head: WidgetPage.Head?, blocks: [Block])

	/// The widgets that say something of today, which nobody knows before the keyboard closes that day.
	private static let ofToday = Set(["speed_day", "goal", "words", "typing_time", "number", "dashboard"])
	static let dash = "–"

	let catalog: WidgetCatalog
	let say: WidgetSay
	let world: WidgetWorld
	/// The numbers, nil without statistics to read.
	let figures: Figures?
	let weekStart, today: Int

	public init(_ world: WidgetWorld, say: WidgetSay, catalog: WidgetCatalog) {
		(self.catalog, self.say, self.world) = (catalog, say, world)
		weekStart = WidgetSay.weekStart(say.locale)
		let name = Statistics.name(of: world.now)
		today = DayNumber.of(name)
		figures = world.told.statistics.map { [weekStart] in
			Figures(
				$0, today: name, weekStart: weekStart, keys: world.given?.tally?.keys?[world.worn?.layout.id ?? ""] ?? [:],
				languages: world.given?.tally?.languages ?? [:], catalog: catalog)
		}
	}

	/// The measures to draw by.
	public var look: WidgetCatalog.Look { catalog.look }

	// ======= Pages =======

	/// What a widget shows at a size.
	public func page(_ choice: WidgetChoice, _ size: WidgetSize) -> WidgetPage {
		let row = catalog.row(choice.widget)
		var face = WidgetFace(self, row, choice, size)
		let shown = face.shown()
		return WidgetPage(
			head: size.isOnLockScreen ? nil : shown.head, blocks: shown.blocks,
			spoken: ([say("name.\(row.id)")] + face.spoken).filter { !$0.isEmpty }.joined(separator: ", "), link: face.link, isPrivate: row.private, isSilent: face.isSilent)
	}

	/// The colors of a widget.
	public func tones(_ choice: WidgetChoice, isDark: Bool) -> WidgetTones? {
		world.worn.map { WidgetTones($0.tones(choice.color, isDark: isDark), transparency: choice.transparency, catalog: catalog) }
	}

	/// The words that say why a widget has nothing to show: a title, and what to do.
	enum Silence: Equatable {
		case apart, off, never, old, unreadable, empty, counting, unopened, noClips, noNote

		/// The names of the two texts.
		var texts: (title: String, hint: String?) {
			switch self {
			case .apart: return ("state.apart", "state.apart_hint")
			case .off: return ("state.off", "state.turn_on")
			case .never: return ("state.never", "state.never_hint")
			case .old: return ("state.old", "state.old_hint")
			case .unreadable: return ("state.unreadable", "state.old_hint")
			case .empty: return ("state.empty", "state.empty_hint")
			case .counting: return ("state.empty", "page.counting")
			case .unopened: return ("state.unopened", "state.unopened_hint")
			case .noClips: return ("state.no_clips", nil)
			case .noNote: return ("state.no_note", nil)
			}
		}
	}

	/// Why a widget of numbers has none, or nil when it may have some.
	func silence(_ row: WidgetCatalog.Row, _ choice: WidgetChoice) -> Silence? {
		switch world.told {
		case .apart: return .apart
		case .off: return .off
		case .never: return .never
		case .unreadable: return .unreadable
		case .erased, .nothing: return .empty
		case .old(_, let since):
			if WidgetFaces.ofToday.contains(row.id) { return .old }
			// A row of days that nobody could follow since two days is not known to go on.
			let gap = today - DayNumber.of(Statistics.name(of: since))
			if row.id == "streak", gap > 1 { return .old }
		case .fresh: break
		}
		if row.counts.isEmpty { return nil }
		let tally = world.given?.tally
		return (row.id == "languages" ? tally?.languages == nil : tally?.keys == nil) ? .counting : nil
	}

	/// The last day the keyboard told something of, when that is not today.
	var lastTold: String? {
		guard case .old(_, let since) = world.told else { return nil }
		return say("text.last_numbers", ["date": say.day(Statistics.name(of: since))])
	}
}
