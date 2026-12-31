// apps/ergoptia/src/ios/src/app/FeedbackEvents.swift

import KeyboardCore
import SwiftUI

/// What each event gives to the hand and to the ear: all of them, then group by group.
struct FeedbackEventsPage: View {
	let title: String
	@EnvironmentObject private var model: AppModel

	var body: some View {
		let catalog = model.desk.catalog
		List {
			if !model.settings.flag("vibrate"), !model.settings.flag("sound") { Text(Texts.Feedback.off) }
			EventLine(id: FeedbackChoices.all, name: Texts.Feedback.all, event: Happening.letter.rawValue)
			// The keys first, which are touched most.
			ForEach(catalog.groups.reversed()) { group in
				let events = catalog.events(of: group)
				Section {
					DisclosureGroup(group.name) {
						EventLine(id: FeedbackChoices.ofGroup + group.id, name: Texts.Feedback.wholeGroup, event: events[0].id)
						ForEach(events.filter { Happening(rawValue: $0.id) != nil }) { event in EventLine(id: event.id, name: event.name, event: event.id) }
					}
					.accessibilityIdentifier("feel-group-\(group.id)")
				}
			}
		}
		.pageFrame()
		.navigationTitle(title)
	}
}

/// One event, a group or all of them: what it gives, and the page that changes it.
private struct EventLine: View {
	let id: String
	let name: String
	/// The event that lets it be tried.
	let event: String
	@EnvironmentObject private var model: AppModel

	var body: some View {
		NavigationLink {
			EventPage(id: id, name: name, event: event)
		} label: {
			VStack(alignment: .leading) {
				Text(name)
				Text(
					Texts.Feedback.both.with("vibration", model.desk.vibrationName(id, model.settings))
						.with("sound", model.desk.soundName(id, model.settings))
				)
				.font(.footnote).foregroundStyle(Color.beside)
			}
		}
		.accessibilityIdentifier("feel-\(id)")
	}
}

private struct EventPage: View {
	let id: String
	let name: String
	let event: String
	@EnvironmentObject private var model: AppModel

	private func choice(felt: Bool) -> Binding<String> {
		.init(get: { model.settings.choice(felt: felt, id) }, set: { model.settings.choose(felt: felt, id, $0) })
	}

	var body: some View {
		List {
			NavigationLink {
				VibrationList(id: id, event: event, chosen: choice(felt: true))
			} label: {
				ValueRow(title: Texts.Feedback.vibration, value: model.desk.vibrationName(id, model.settings))
			}
			NavigationLink {
				SoundList(
					title: Texts.Feedback.sound, first: FeedbackCatalog.plain(id), event: event, id: id, isForKeys: false,
					chosen: choice(felt: false))
			} label: {
				ValueRow(title: Texts.Feedback.sound, value: model.desk.soundName(id, model.settings))
			}
			Button(Texts.Feedback.tryNow) { model.desk.give(event, model.settings) }
		}
		.pageFrame()
		.navigationTitle(name)
		.navigationBarTitleDisplayMode(.inline)
	}
}

/// The vibrations, each with its drawing; one touched is felt and chosen.
private struct VibrationList: View {
	let id: String
	let event: String
	@Binding var chosen: String
	@EnvironmentObject private var model: AppModel

	var body: some View {
		let own = FeedbackStyle.own(model.settings).keys.sorted()
		List {
			Section {
				ForEach(FeedbackCatalog.plain(id), id: \.self) { choice in
					ChoiceLine(name: FeedbackDesk.plain(choice, id) ?? choice, isChosen: choice == chosen) {
						chosen = choice
						model.desk.give(event, model.settings)
					}
				}
			}
			if !own.isEmpty { Section { ForEach(own, id: \.self, content: line) } }
			Section { ForEach(model.desk.catalog.rhythms.map(\.id), id: \.self, content: line) }
		}
		.pageFrame()
		.navigationTitle(Texts.Feedback.vibration)
		.navigationBarTitleDisplayMode(.inline)
	}

	@ViewBuilder
	private func line(_ choice: String) -> some View {
		if let rhythm = model.desk.rhythm(choice, model.settings) {
			ChoiceLine(name: rhythm.name, isChosen: choice == chosen, beside: { RhythmDrawing(rhythm: rhythm, least: model.desk.catalog.limits.drawn) }) {
				chosen = choice
				model.desk.feel(rhythm, model.settings)
			}
		}
	}
}
