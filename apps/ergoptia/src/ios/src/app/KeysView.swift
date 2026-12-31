// apps/ergoptia/src/ios/src/app/KeysView.swift

import KeyboardCore
import SwiftUI

/// SwiftUI has a Layout too.
private typealias Keys = KeyboardCore.Layout

/// The keys of a layout, row after row, each with its four levels: a tap changes one.
struct KeysView: View {
	@EnvironmentObject private var model: AppModel

	/// The layout in use, which the first change makes another one.
	private var layout: String { model.settings.layout }

	private func changed(_ layout: Keys?, _ origin: LayoutItem?) -> Set<String> {
		guard let layout, let origin, let first = try? Store.layout(origin.id) else { return [] }
		return Personal.changed(layout, from: first)
	}

	var body: some View {
		let whole = try? Store.layout(layout, model.settings)
		let origin = model.origin(of: layout)
		let keys = changed(whole, origin)
		List {
			if let board = whole?.big {
				BigKeysGuide(board: board)
			} else if let whole {
				ForEach(Array(Board.rows.enumerated()), id: \.offset) { _, codes in
					Section {
						ForEach(codes.filter { whole.rows[$0] != nil }, id: \.self) { code in
							NavigationLink {
								KeyView(code: code, name: whole.drawn(whole.value(code, [])), was: whole.rows[code] ?? [], isChanged: keys.contains(code))
							} label: {
								HStack {
									ForEach(0..<4, id: \.self) { level in
										let sign = whole.drawn(whole.value(code, .init(rawValue: level)))
										Text(sign.isEmpty ? " " : sign).frame(maxWidth: .infinity)
											.foregroundStyle(level == 0 ? Color.primary : Color.beside)
									}
									if keys.contains(code) { Image(systemName: "pencil").accessibilityLabel("Changée") }
								}
							}
							.accessibilityIdentifier("change-\(code)")
						}
					}
				}
				if !keys.isEmpty {
					Button(Texts.Keys.reset, role: .destructive) { model.resetKeys(of: layout) }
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
	private static let levels = ["Seule", "Avec Majuscule", "Avec AltGr", Texts.Keys.altgrShift]

	let code, name: String
	/// What it writes now, level by level.
	let was: [String?]
	/// Whether the original writes something else.
	let isChanged: Bool
	@EnvironmentObject private var model: AppModel
	@Environment(\.dismiss) private var dismiss
	@State private var texts: [String]

	init(code: String, name: String, was: [String?], isChanged: Bool) {
		(self.code, self.name, self.was, self.isChanged) = (code, name, was, isChanged)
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
					if isDead(level) { Text(Texts.Keys.dead).aroundRows() }
				}
			}
			Button("Enregistrer") {
				let values = texts.indices.map { texts[$0].isEmpty ? (isDead($0) ? was[$0] : nil) : texts[$0] }
				model.change(key: code, to: values)
				dismiss()
			}
			.accessibilityIdentifier("key-save")
			if isChanged {
				Button(Texts.Keys.resetOne, role: .destructive) {
					model.change(key: code, to: nil)
					dismiss()
				}
			}
		}
		.pageFrame()
		.navigationTitle("Touche « \(name) »")
		.navigationBarTitleDisplayMode(.inline)
	}
}
