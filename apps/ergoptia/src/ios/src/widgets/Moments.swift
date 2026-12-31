// apps/ergoptia/src/ios/src/widgets/Moments.swift

import AppIntents
import SwiftUI
import WidgetKit

/// What a widget draws at a time.
struct Moment: TimelineEntry {
	let date: Date
	let choice: WidgetChoice
	let faces: WidgetFaces
}

/// When the widgets are drawn. The keyboard asks for it when it closes with new figures; the clock does it for the rest: a
/// day that ends must take « today » away, and iOS may not listen to a keyboard.
enum Moments {
	/// How long a drawing stands without news. iOS gives a widget some forty drawings a day.
	private static let longest: TimeInterval = 60 * 60

	private static func moment(_ choice: WidgetChoice, _ world: WidgetWorld) throws -> Moment {
		Moment(date: world.now, choice: choice, faces: WidgetFaces(world, say: try WidgetFiles.say(), catalog: try WidgetFiles.catalog()))
	}

	/// What the widgets are made of comes with the app: without it there is nothing to draw, and no text to say so.
	private static func made<Made>(_ make: () throws -> Made) -> Made {
		do { return try make() } catch { fatalError("the widgets cannot read what the app carries: \(error)") }
	}

	/// The made-up numbers of the gallery, never shown as those of the user.
	static func example(_ choice: WidgetChoice) -> Moment { made { try moment(choice, WidgetFiles.example(Date())) } }

	static func now(_ choice: WidgetChoice, isExample: Bool) -> Moment {
		isExample ? example(choice) : made { try moment(choice, WidgetFiles.world(Date())) }
	}

	static func line(_ choice: WidgetChoice) -> Timeline<Moment> {
		let now = Date()
		// Read once: the same files say what tomorrow knows of today.
		let moments = made { try [now, Told.dayEnds(after: now)].map { try moment(choice, WidgetFiles.world($0)) } }
		askForAll()
		return Timeline(entries: moments, policy: .after(now + longest))
	}

	/// Tells the keyboard which widgets there are, so that it counts for them alone.
	private static func askForAll() {
		WidgetCenter.shared.getCurrentConfigurations { @Sendable found in
			switch found {
			case .success(let all): WidgetFiles.ask(Set(all.map(\.kind)))
			case .failure(let error): Folders.log.error("iOS does not tell which widgets there are: \(error)")
			}
		}
	}
}

/// For iOS 16, whose widgets have no menu here.
struct PlainMoments: TimelineProvider {
	let choice: WidgetChoice

	func placeholder(in context: Context) -> Moment { Moments.example(choice) }

	func getSnapshot(in context: Context, completion: @escaping (Moment) -> Void) { completion(Moments.now(choice, isExample: context.isPreview)) }

	func getTimeline(in context: Context, completion: @escaping (Timeline<Moment>) -> Void) { completion(Moments.line(choice)) }
}

/// What a menu of iOS changes in a widget.
@available(iOS 17, *)
protocol WidgetMenu: WidgetConfigurationIntent {
	func choose(_ choice: inout WidgetChoice)
}

@available(iOS 17, *)
struct ChosenMoments<Menu: WidgetMenu>: AppIntentTimelineProvider {
	let choice: WidgetChoice

	private func chosen(_ menu: Menu) -> WidgetChoice {
		var choice = choice
		menu.choose(&choice)
		return choice
	}

	func placeholder(in context: Context) -> Moment { Moments.example(choice) }

	func snapshot(for menu: Menu, in context: Context) async -> Moment { Moments.now(chosen(menu), isExample: context.isPreview) }

	func timeline(for menu: Menu, in context: Context) async -> Timeline<Moment> { Moments.line(chosen(menu)) }
}
