// apps/ergoptia/src/ios/src/app/RowView.swift

import KeyboardCore
import SwiftUI

/// The keys of a row, to add, to move, to widen and to remove, or a whole row ready to be taken.
struct RowView: View {
	let row: SettingsCatalog.Row
	@EnvironmentObject private var model: AppModel
	@State private var keys = RowKeys("")

	private func name(_ item: RowKeys.Item) -> String {
		if item.isText { return "Bouton personnalisé" }
		return model.catalog.actions.first { $0.id == item.action }?.name ?? item.action
	}

	var body: some View {
		List {
			Section {
				Menu("Prendre un modèle") {
					ForEach(model.catalog.rows, id: \.self) { ready in
						Button {
							keep(RowKeys(ready.keys), isEven: keys.isEven)
						} label: {
							Text(ready.name)
							Text(ready.why)
						}
					}
				}
				.accessibilityIdentifier("row-models")
				Toggle("Touches de même largeur", isOn: .init(get: { keys.isEven }, set: { keep(keys, isEven: $0) }))
				if model.settings.isChosen(row.id) {
					Button("Remettre la rangée d’origine") {
						model.settings.restore(row.id)
						keys = RowKeys(model.settings.text(row.id))
					}
				}
			} footer: {
				Text("★ et Entrée restent toujours quelque part : une rangée sans elles les reçoit.").aroundRows()
			}
			Section {
				ForEach(keys.items) { item in
					VStack(alignment: .leading) {
						Text(name(item))
						if item.isText { texts(item) }
						if !keys.isEven, !item.isCut {
							Slider(value: width(item), in: RowKeys.widths, step: 0.1) { Text("Largeur de \(name(item))") }
						}
					}
				}
				.onMove { places, place in change { $0.move(places, to: place) } }
				.onDelete { places in change { $0.remove(places) } }
				Menu("Ajouter une touche") {
					ForEach(model.catalog.actions) { action in Button(action.name) { change { $0.add(action.id) } } }
				}
				.accessibilityIdentifier("row-add")
			}
			PreviewRow()
		}
		.environment(\.editMode, .constant(.active))
		.pageFrame()
		.navigationTitle(row.label)
		.navigationBarTitleDisplayMode(.inline)
		.onAppear { keys = RowKeys(model.settings.text(row.id)) }
	}

	private func keep(_ new: RowKeys, isEven: Bool) {
		keys = new
		keys.isEven = isEven
		model.settings[row.id] = .text(keys.row)
	}

	private func change(_ act: (inout RowKeys) -> Void) {
		var new = keys
		act(&new)
		keep(new, isEven: new.isEven)
	}

	private func width(_ item: RowKeys.Item) -> Binding<Double> {
		.init(
			get: { item.width },
			set: { width in
				var changed = item
				changed.width = width
				change { $0.change(changed) }
			})
	}

	/// What a key of the user's own writes, and what is drawn on it.
	@ViewBuilder
	private func texts(_ item: RowKeys.Item) -> some View {
		ForEach([\RowKeys.Item.text, \RowKeys.Item.label], id: \.self) { path in
			TextField(
				path == \RowKeys.Item.text ? "Ce qu’elle écrit" : "Ce qui est dessiné, si c’est autre chose",
				text: .init(
					get: { item[keyPath: path] },
					set: { text in
						var changed = item
						changed[keyPath: path] = text
						change { $0.change(changed) }
					})
			)
			.autocorrectionDisabled().textInputAutocapitalization(.never)
		}
	}
}
