// apps/ergoptia/src/ios/src/app/RowParts.swift

import KeyboardCore
import SwiftUI

/// The name of a row and what it does, one under the other: every row of the pages begins so.
struct Named: View {
	let title: String
	var help: String?

	var body: some View {
		VStack(alignment: .leading) {
			Text(title)
			if let help, !help.isEmpty { Text(help).font(.footnote).foregroundStyle(Color.beside).fixedSize(horizontal: false, vertical: true) }
		}
	}
}

/// What iOS lacks and Android has, at the same place: its name says so, and a press says why. VoiceOver reads both at once.
struct MissingRow: View {
	let title: String
	let reason: String
	@State private var isTold = false

	var body: some View {
		Button {
			isTold.toggle()
		} label: {
			VStack(alignment: .leading) {
				Text(title)
				if isTold { Text(reason).font(.footnote).fixedSize(horizontal: false, vertical: true) }
			}
			.foregroundStyle(Color.beside)
		}
		.accessibilityLabel("\(title). \(reason)")
	}
}

/// The arrow at the end of a row that was changed: it puts the row back, and the page then offers to take that back.
struct OriginButton: View {
	let row: SettingsCatalog.Row
	@EnvironmentObject private var model: AppModel

	var body: some View {
		if model.isChanged(row) {
			Button {
				model.restore(row)
			} label: {
				Image(systemName: "arrow.uturn.backward").frame(minWidth: OriginButton.target, minHeight: OriginButton.target)
			}
			.buttonStyle(.borderless)
			.accessibilityLabel("\(row.label) : \(Texts.Settings.originOnly)")
			.accessibilityIdentifier("origin-\(row.id)")
		}
	}

	/// The least side of what a finger presses.
	private static let target = CGFloat(Tuning.Pages.target)
}

/// Says what was just put back, and takes it back on demand. It stays until then or until the next change.
struct UndoBar: View {
	@EnvironmentObject private var model: AppModel

	var body: some View {
		if let undo = model.undo {
			HStack {
				Text(undo.said).fixedSize(horizontal: false, vertical: true)
				Spacer()
				Button(Texts.Settings.takeBack) { model.takeBack() }.accessibilityIdentifier("take-back")
				Button { model.undo = nil } label: { Image(systemName: "xmark") }.accessibilityLabel(Texts.Settings.close)
			}
			.padding()
			.background(.regularMaterial)
			.accessibilityElement(children: .contain)
		}
	}
}

extension AppModel {
	/// The settings before the last thing put back, and what is said of it.
	struct Undo {
		let said: String
		let settings: Settings
	}

	/// Puts one row back as it was at first.
	func restore(_ row: SettingsCatalog.Row) {
		let before = settings
		if let key = exception(row) { settings.restore(key) } else { settings.restore([row]) }
		tell(Texts.Settings.originDone.with("name", row.label), before)
	}

	private func tell(_ said: String, _ before: Settings) {
		undo = Undo(said: said, settings: before)
		UIAccessibility.post(notification: .announcement, argument: said)
	}

	func takeBack() {
		guard let undo else { return }
		settings.replace(by: undo.settings)
		self.undo = nil
	}

	/// Asks before the rows of a page go back to their first values, showing what that changes.
	func askOrigin(of page: SettingsCatalog.Page) {
		var usual = settings
		usual.restore(page.rows)
		replacement = Replacement(title: Texts.Settings.originPage, done: Texts.Settings.originPageDone, settings: usual)
	}
}
