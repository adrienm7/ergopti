// apps/ergoptia/src/ios/src/app/FeedbackRows.swift

import KeyboardCore
import SwiftUI

/// The way to the ready-made styles, each of which sets everything at once.
struct FeedbackStylesRow: View {
	let title: String

	var body: some View { NavigationLink { FeedbackStylesPage(title: title) } label: { Text(title) }.accessibilityIdentifier("feel-styles") }
}

private struct FeedbackStylesPage: View {
	let title: String
	@EnvironmentObject private var model: AppModel
	/// The settings before the last style, and what it was called.
	@State private var before: (settings: Settings, said: String)?
	@Environment(\.colorScheme) private var scheme

	var body: some View {
		let catalog = model.desk.catalog
		List {
			if let before {
				Section {
					Text(before.said)
					Button(Texts.Feedback.cancel) {
						model.settings = before.settings
						self.before = nil
					}
					.accessibilityIdentifier("feel-style-undo")
				}
			}
			if let theme = model.settings.matching(catalog, isDark: scheme == .dark) {
				Button {
					before = (model.settings, Texts.Feedback.themed.with("name", theme.name))
					model.settings.wear(theme, isDark: scheme == .dark)
				} label: {
					described(Texts.Feedback.theme.with("name", theme.name), Texts.Feedback.themeHelp)
				}
				.accessibilityIdentifier("feel-style-theme")
			}
			ForEach(catalog.styles) { style in
				Button {
					before = (model.settings, Texts.Feedback.applied.with("name", style.name))
					FeedbackStyle(style).wear(&model.settings, catalog)
					model.desk.give(Happening.letter.rawValue, model.settings)
				} label: {
					described(style.name, style.help)
				}
				.accessibilityIdentifier("feel-style-\(style.id)")
			}
		}
		.pageFrame()
		.navigationTitle(title)
	}

	private func described(_ name: String, _ help: String) -> some View {
		VStack(alignment: .leading) {
			Text(name).foregroundStyle(Color.primary)
			Text(help).font(.footnote).foregroundStyle(Color.beside)
		}
	}
}

/// A few keys that do what theirs does.
struct FeedbackTries: View {
	@EnvironmentObject private var model: AppModel

	var body: some View {
		let catalog = model.desk.catalog
		VStack(alignment: .leading) {
			LazyVGrid(columns: [GridItem(.adaptive(minimum: CGFloat(Tuning.Themes.width)))]) {
				ForEach(catalog.tries, id: \.event) { one in
					Button(one.name) { model.desk.give(one.event, model.settings) }
						.buttonStyle(.bordered)
						.accessibilityLabel(Texts.Feedback.tryIt.with("what", catalog.events.first { $0.id == one.event }?.name ?? one.name))
				}
			}
			Text(Texts.Feedback.noForceIos).font(.footnote).foregroundStyle(Color.beside)
		}
	}
}

/// The main sound of the keys.
struct MainSoundRow: View {
	let row: SettingsCatalog.Row
	@EnvironmentObject private var model: AppModel

	var body: some View {
		let desk = model.desk
		let chosen = Binding(get: { model.settings.text(row.id) }, set: { model.settings[row.id] = .text($0) })
		NavigationLink {
			SoundList(title: row.label, first: [desk.catalog.phoneSound.id], event: Happening.letter.rawValue, isForKeys: true, chosen: chosen)
		} label: {
			ValueRow(title: row.label, value: desk.catalog.soundName(chosen.wrappedValue) ?? "")
		}
		.accessibilityIdentifier(row.id)
	}
}

/// Takes a sound of the user's own from a file.
struct OwnSoundRow: View {
	@EnvironmentObject private var model: AppModel
	@State private var isChoosing = false

	var body: some View {
		let limits = model.desk.catalog.limits
		Button {
			isChoosing = true
		} label: {
			VStack(alignment: .leading) {
				Text(Store.ownSound == nil ? Texts.Feedback.choose : Texts.Feedback.change)
				Text(Texts.Feedback.chooseHint.with("milliseconds", limits.soundMs).with("kilobytes", limits.soundBytes / 1000))
					.font(.footnote).foregroundStyle(Color.beside)
			}
		}
		.accessibilityIdentifier("sound-own")
		.fileImporter(isPresented: $isChoosing, allowedContentTypes: [.audio]) { result in
			do {
				if let refusal = try model.desk.keep(sound: model.read(result.get())) { return model.problem = Texts.Feedback.unread.with("why", refusal) }
				model.settings["soundSet"] = .text(model.desk.catalog.ownSound.id)
				model.desk.give(Happening.letter.rawValue, model.settings)
			} catch { model.problem = Texts.Feedback.unread.with("why", error.localizedDescription) }
		}
	}
}

/// Every sound by family, with what finds one among many. One touched is chosen and heard, and a button lets each be heard
/// without choosing it.
struct SoundList: View {
	let title: String
	/// The choices that are no sound of ours, before the others.
	let first: [String]
	/// The event whose key is heard, and the name of what is chosen for.
	let event: String
	var id = FeedbackChoices.all
	@Binding var chosen: String
	@State private var asked: FeedbackCatalog.Asked
	@EnvironmentObject private var model: AppModel

	init(title: String, first: [String], event: String, id: String = FeedbackChoices.all, isForKeys: Bool, chosen: Binding<String>) {
		(self.title, self.first, self.event, self.id) = (title, first, event, id)
		_chosen = chosen
		_asked = State(initialValue: .init(isForKeys: isForKeys))
	}

	var body: some View {
		let catalog = model.desk.catalog
		let shelves = catalog.shelves(asked, model.settings)
		let liked = FeedbackCatalog.liked(model.settings)
		List {
			Section {
				Button(Texts.Feedback.chance) {
					if let any = shelves.flatMap(\.sounds).randomElement() { take(any.id) }
				}
				.accessibilityIdentifier("sound-chance")
				Toggle(Texts.Feedback.favorites, isOn: $asked.isFavorite)
			}
			if asked == .init(isForKeys: asked.isForKeys) {
				Section {
					ForEach(first + (Store.ownSound == nil ? [] : [catalog.ownSound.id]), id: \.self) { choice in
						ChoiceLine(name: FeedbackDesk.plain(choice, id) ?? catalog.soundName(choice) ?? choice, isChosen: choice == chosen) { take(choice) }
					}
				}
			}
			if shelves.isEmpty { Text(Texts.Feedback.noneFound) }
			ForEach(shelves) { shelf in
				Section {
					ForEach(shelf.sounds) { sound in
						HStack {
							ChoiceLine(name: sound.name, isChosen: sound.id == chosen) { take(sound.id) }
							Button {
								model.desk.listen(sound.id, like: event, model.settings)
							} label: {
								Image(systemName: "speaker.wave.2")
							}
							.accessibilityLabel(Texts.Feedback.listenTo.with("name", sound.name))
							Button {
								FeedbackCatalog.like(sound.id, &model.settings)
							} label: {
								Image(systemName: liked.contains(sound.id) ? "heart.fill" : "heart")
							}
							.accessibilityLabel(Texts.Feedback.favorite.with("name", sound.name))
							.accessibilityAddTraits(liked.contains(sound.id) ? .isSelected : [])
						}
						.buttonStyle(.borderless)
					}
				} header: {
					Text(shelf.family.name).aroundRows()
				}
			}
		}
		.searchable(text: $asked.text, prompt: Texts.Feedback.search)
		.pageFrame()
		.navigationTitle(title)
		.navigationBarTitleDisplayMode(.inline)
	}

	private func take(_ choice: String) {
		chosen = choice
		if FeedbackDesk.plain(choice, id) == nil { model.desk.listen(choice, like: event, model.settings) }
	}
}

/// A line of a list of which one is chosen.
struct ChoiceLine<Beside: View>: View {
	let name: String
	let isChosen: Bool
	@ViewBuilder let beside: Beside
	let take: @MainActor () -> Void

	var body: some View {
		Button(action: take) {
			HStack {
				Text(name).foregroundStyle(Color.primary)
				Spacer()
				beside
				if isChosen { Image(systemName: "checkmark") }
			}
			.contentShape(Rectangle())
		}
		.accessibilityAddTraits(isChosen ? .isSelected : [])
	}
}

extension ChoiceLine where Beside == EmptyView {
	init(name: String, isChosen: Bool, take: @escaping @MainActor () -> Void) {
		self.init(name: name, isChosen: isChosen, beside: { EmptyView() }, take: take)
	}
}
