// apps/ergoptia/src/ios/src/app/KeysView.swift

import KeyboardCore
import SwiftUI

/// SwiftUI has a Layout too.
private typealias Keys = KeyboardCore.Layout

/// The keys of a layout, row after row, each with its four levels: a tap changes one.
struct KeysView: View {
	let layout: String
	@EnvironmentObject private var model: AppModel

	var body: some View {
		let plain = try? Store.layout(layout)
		let keys = model.settings.ownKeys(layout)
		List {
			if let board = plain?.big {
				BigKeysGuide(board: board)
			} else if let whole = plain?.changed(keys) {
				ForEach(Array(Board.rows.enumerated()), id: \.offset) { _, codes in
					Section {
						ForEach(codes.filter { whole.rows[$0] != nil }, id: \.self) { code in
							NavigationLink {
								KeyView(layout: layout, code: code, name: whole.drawn(whole.value(code, [])), was: whole.rows[code] ?? [])
							} label: {
								HStack {
									ForEach(0..<4, id: \.self) { level in
										let sign = whole.drawn(whole.value(code, .init(rawValue: level)))
										Text(sign.isEmpty ? " " : sign).frame(maxWidth: .infinity)
											.foregroundStyle(level == 0 ? Color.primary : Color.beside)
									}
									if keys[code] != nil { Image(systemName: "pencil").accessibilityLabel("Changée") }
								}
							}
							.accessibilityIdentifier("change-\(code)")
						}
					}
				}
				if !keys.isEmpty {
					Button("Remettre toutes les touches d’origine", role: .destructive) { model.settings.forgetKeys(of: layout) }
				}
			}
		}
		.pageFrame()
		.navigationTitle(model.layoutName)
		.navigationBarTitleDisplayMode(.inline)
	}
}

/// How each text is written on a board of big keys: these have no rows, and nothing to change.
private struct BigKeysGuide: View {
	let board: BigBoard

	var body: some View {
		if board.guide.isEmpty {
			Text("Les grandes touches de ce clavier montrent toutes leurs lettres et ne se changent pas.").foregroundStyle(Color.beside)
		} else {
			ForEach(Array(board.guide.enumerated()), id: \.offset) { _, line in
				LabeledContent(line.text, value: line.how)
			}
		}
	}
}

/// What one key writes, alone and with what is held.
private struct KeyView: View {
	private static let levels = ["Seule", "Avec Majuscule", "Avec AltGr", "Avec AltGr et Majuscule"]

	let layout, code, name: String
	/// What it writes now, level by level.
	let was: [String?]
	@EnvironmentObject private var model: AppModel
	@Environment(\.dismiss) private var dismiss
	@State private var texts: [String]

	init(layout: String, code: String, name: String, was: [String?]) {
		(self.layout, self.code, self.name, self.was) = (layout, code, name, was)
		_texts = State(initialValue: was.map { Keys.deadKey($0) == nil ? $0 ?? "" : "" })
	}

	private func isDead(_ level: Int) -> Bool { Keys.deadKey(was[level]) != nil }

	var body: some View {
		List {
			ForEach(texts.indices, id: \.self) { level in
				Section {
					TextField(isDead(level) ? "Touche morte" : "Rien", text: $texts[level]).autocorrectionDisabled()
						.textInputAutocapitalization(.never).accessibilityIdentifier("level-\(level)").accessibilityLabel(KeyView.levels[level])
				} header: {
					Text(KeyView.levels[level]).aroundRows()
				} footer: {
					if isDead(level) { Text("Laissée vide, la touche morte reste.").aroundRows() }
				}
			}
			Button("Enregistrer") {
				let values = texts.indices.map { texts[$0].isEmpty ? (isDead($0) ? was[$0] : nil) : texts[$0] }
				model.settings.change(code, of: layout, to: values)
				dismiss()
			}
			.accessibilityIdentifier("key-save")
			if model.settings.ownKeys(layout)[code] != nil {
				Button("Remettre la touche d’origine", role: .destructive) {
					model.settings.change(code, of: layout, to: nil)
					dismiss()
				}
			}
		}
		.pageFrame()
		.navigationTitle("Touche « \(name) »")
		.navigationBarTitleDisplayMode(.inline)
	}
}
