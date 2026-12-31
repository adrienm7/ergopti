// apps/ergoptia/src/ios/src/app/WidgetsView.swift

import KeyboardCore
import SwiftUI
import WidgetKit

/// The way to the pictures of the widgets.
struct WidgetsRow: View {
	let title: String

	var body: some View {
		NavigationLink(title) { WidgetsView() }.accessibilityIdentifier("widgets")
	}
}

/// Every widget as it is drawn on the home screen, at each of its sizes. iOS lets no app add one: the page says how.
struct WidgetsView: View {
	private struct Read {
		let say: WidgetSay
		let catalog: WidgetCatalog
		let real, example: WidgetFaces
	}

	@State private var read: Read?

	var body: some View {
		List {
			if let read {
				Section {
					ForEach(["intro", "home_screen", "lock_screen", "edit", "delay"], id: \.self) { text in
						Text(read.say("page.\(text)").replacingOccurrences(of: "{app}", with: Bundle.appName))
					}
				}
				ForEach(read.catalog.groups, id: \.self) { group in
					Section {
						ForEach(read.catalog.rows.filter { $0.group == group }) { row in
							WidgetSample(row: row, say: read.say, real: read.real, example: read.example)
						}
					} header: {
						Text(read.say("group.\(group)")).aroundRows()
					}
				}
			}
		}
		.pageFrame()
		.navigationTitle("Widgets")
		.onAppear {
			do {
				let (say, catalog, now) = (try WidgetFiles.say(), try WidgetFiles.catalog(), Date())
				read = Read(
					say: say, catalog: catalog, real: WidgetFaces(try WidgetFiles.world(now), say: say, catalog: catalog),
					example: WidgetFaces(try WidgetFiles.example(now), say: say, catalog: catalog))
			} catch { fatalError("the app carries no data for its widgets: \(error)") }
		}
	}
}

/// One widget with its name and what it is for. Its pictures hold the numbers of the user, or made-up ones that say so.
private struct WidgetSample: View {
	let row: WidgetCatalog.Row
	let say: WidgetSay
	let real, example: WidgetFaces
	@Environment(\.colorScheme) private var scheme
	private static let corner: CGFloat = 22

	/// The place each size takes on a screen of 390 points, as Apple gives it to those who draw widgets.
	private static func place(_ size: WidgetSize) -> CGSize? {
		switch size {
		case .circle: return CGSize(width: 76, height: 76)
		case .bar: return CGSize(width: 172, height: 76)
		case .small: return CGSize(width: 158, height: 158)
		case .medium: return CGSize(width: 338, height: 158)
		case .large: return CGSize(width: 338, height: 354)
		case .inline, .extra: return nil
		}
	}

	var body: some View {
		let choice = WidgetChoice(row.id)
		let sizes = WidgetSize.all(row).filter { WidgetSample.place($0) != nil }.reversed()
		let isExample = real.page(choice, sizes.first ?? .small).isSilent
		VStack(alignment: .leading, spacing: 8) {
			Text(say("name.\(row.id)")).font(.headline)
			Text(say("about.\(row.id)")).foregroundStyle(Color.beside)
			ScrollView(.horizontal, showsIndicators: false) {
				HStack(alignment: .top, spacing: 12) {
					ForEach(Array(sizes), id: \.self) { picture(isExample ? example : real, choice, $0) }
				}
				.padding(.vertical, 4)
			}
			if isExample { Text(say("page.example")).font(.footnote).foregroundStyle(Color.beside) }
			if row.private { Text(say("page.private")).font(.footnote).foregroundStyle(Color.beside) }
			if row.isCounted { Text(say("page.counting")).font(.footnote).foregroundStyle(Color.beside) }
		}
		.accessibilityIdentifier("widget-\(row.id)")
	}

	@ViewBuilder
	private func picture(_ faces: WidgetFaces, _ choice: WidgetChoice, _ size: WidgetSize) -> some View {
		if let place = WidgetSample.place(size) {
			let isLocked = size.isOnLockScreen
			let paint = WidgetPaint(tones: isLocked ? nil : faces.tones(choice, isDark: scheme == .dark))
			WidgetPageView(page: faces.page(choice, size), size: size, paint: paint, look: faces.look)
				.padding(isLocked ? 6 : 16)
				.frame(width: place.width, height: place.height)
				// The lock screen draws in white over a picture of the user.
				.background(isLocked ? AnyShapeStyle(Color(white: 0.16)) : paint.ground)
				.clipShape(RoundedRectangle(cornerRadius: size == .circle ? place.width / 2 : WidgetSample.corner, style: .continuous))
				.environment(\.colorScheme, isLocked ? .dark : scheme)
				.environment(\.isWidgetPicture, true)
		}
	}
}

/// The note that the widget shows.
struct NoteView: View {
	@EnvironmentObject private var model: AppModel
	@State private var note = ""
	@FocusState private var isWriting: Bool

	var body: some View {
		TextEditor(text: $note).padding(.horizontal).focused($isWriting).accessibilityIdentifier("note")
			.navigationTitle(model.widgetText("name.note"))
			.navigationBarTitleDisplayMode(.inline)
			.onAppear {
				note = WidgetFiles.note() ?? ""
				isWriting = true
			}
			.onChange(of: note) { note in
				do { try WidgetFiles.save(note: note) } catch { model.problem = "Note non enregistrée : \(error.localizedDescription)" }
			}
			.onDisappear { WidgetCenter.shared.reloadTimelines(ofKind: "note") }
	}
}

/// The words of the day, one by one, then how long they took.
struct ExerciseView: View {
	@EnvironmentObject private var model: AppModel
	@State private var exercise: Exercise?
	@State private var text = ""
	@FocusState private var isTyping: Bool

	var body: some View {
		VStack(spacing: 24) {
			if let exercise, !exercise.words.isEmpty {
				if let seconds = exercise.seconds {
					Text(model.widgetText("text.finished", ["count": exercise.words.count, "seconds": seconds])).font(.title2)
						.accessibilityIdentifier("exercise-end")
				} else {
					ProgressView(value: Double(exercise.at), total: Double(exercise.words.count))
					Text(exercise.words[exercise.at]).font(.largeTitle.weight(.bold)).minimumScaleFactor(0.5).lineLimit(1)
						.accessibilityIdentifier("exercise-word")
				}
				TextField("", text: $text).textFieldStyle(.roundedBorder).font(.title2).multilineTextAlignment(.center)
					.autocorrectionDisabled().textInputAutocapitalization(.never).focused($isTyping).disabled(exercise.isOver)
					.accessibilityLabel(exercise.isOver ? "" : exercise.words[exercise.at])
					.accessibilityIdentifier("exercise-field")
			} else {
				Text(model.widgetText("state.empty"))
			}
			Spacer()
		}
		.padding()
		.navigationTitle(model.widgetText("shortcut.exercise"))
		.navigationBarTitleDisplayMode(.inline)
		.onAppear {
			do { exercise = Exercise(try model.worn().exercise(Date(), catalog: WidgetFiles.catalog())) } catch {
				model.problem = "Exercice illisible : \(error.localizedDescription)"
			}
			isTyping = true
		}
		.onChange(of: text) { typed in
			if let left = exercise?.typed(typed, now: Date()), left != typed { text = left }
		}
	}
}

/// What a touch of a widget opened, over the menu.
struct OpenedView: View {
	let place: String
	@EnvironmentObject private var model: AppModel
	@Environment(\.dismiss) private var dismiss

	var body: some View {
		NavigationStack {
			page.toolbar {
				ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
			}
		}
	}

	@ViewBuilder
	private var page: some View {
		switch place {
		case "note": NoteView()
		case "exercise": ExerciseView()
		case "layouts": LayoutsView()
		case "hotstrings": HotstringsView()
		case "statistics": StatisticsView()
		default:
			if let page = model.catalog.pages.first(where: { $0.id == place }) { SettingsPageView(page: page) }
		}
	}
}

extension AppModel {
	/// A text of the widgets, with its numbers.
	func widgetText(_ name: String, _ values: [String: Int] = [:]) -> String {
		do {
			let say = try WidgetFiles.say()
			return values.reduce(say(name)) { $0.replacingOccurrences(of: "{\($1.key)}", with: say.number($1.value)) }
		} catch { fatalError("the app carries no texts for its widgets: \(error)") }
	}

	/// What the widgets show of the settings.
	func worn() throws -> Worn { try Store.worn(settings) }

	/// Gives the widgets the settings in force, and asks the keyboard for what those of the phone show.
	func tellWidgets() {
		do { _ = try Store.save(worn()) } catch { Store.log.error("the widgets keep the former settings: \(error)") }
		WidgetCenter.shared.getCurrentConfigurations { @Sendable found in
			if case .success(let all) = found { WidgetFiles.ask(Set(all.map(\.kind))) }
		}
		WidgetCenter.shared.reloadAllTimelines()
	}

	/// Does what a widget was touched for.
	func follow(_ link: WidgetLink) {
		switch link {
		case .open(let place):
			let known = ["stats": "statistics", "words": "words"]
			opened = place == "home" ? nil : Opened(id: known[place] ?? place)
		case .copy(let text):
			UIPasteboard.general.string = text
			said = widgetText("state.copied")
		case .wear, .type:
			do {
				try WidgetFiles.change(link)
				readSettings()
			} catch { problem = "Réglage non enregistré : \(error.localizedDescription)" }
		}
	}
}
