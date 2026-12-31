// apps/ergoptia/src/ios/src/widgets/Moments.swift

import KeyboardCore
import SwiftUI
import WidgetKit

/// What a widget draws at a time.
struct Moment: TimelineEntry {
	let date: Date
	let told: Told
}

/// When the widgets are drawn. The keyboard asks for it when it closes with new figures; the clock does it for the rest: a
/// day that ends must take « today » away, and iOS may not listen to a keyboard.
struct Moments: TimelineProvider {
	/// How long a drawing stands without news. iOS gives a widget some forty drawings a day.
	private static let longest: TimeInterval = 60 * 60

	private static func moment(_ date: Date) -> Moment {
		do { return Moment(date: date, told: try Store.told(now: date)) } catch {
			Store.log.error("a widget cannot read its data: \(error)")
			return Moment(date: date, told: .unreadable)
		}
	}

	func placeholder(in context: Context) -> Moment { Moment(date: Date(), told: .nothing) }

	func getSnapshot(in context: Context, completion: @escaping (Moment) -> Void) { completion(Self.moment(Date())) }

	func getTimeline(in context: Context, completion: @escaping (Timeline<Moment>) -> Void) {
		let now = Date()
		completion(Timeline(entries: [now, Told.dayEnds(after: now)].map(Self.moment), policy: .after(now + Self.longest)))
	}
}
