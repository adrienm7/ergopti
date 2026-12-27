// apps/ergoptia/src/ios/src/app/LayoutsView.swift

import KeyboardCore
import SwiftUI

/// Every layout of the library: searched by name, source or language, kept by language and sorted by what the analysis found.
struct LayoutsView: View {
	@EnvironmentObject private var model: AppModel
	@State private var search = ""

	private var filter: Int { model.settings.number("pickFilter") }
	private var order: Int { model.settings.number("pickOrder") }

	var body: some View {
		let found = model.layouts.found(search, filter: filter, order: order, recent: model.settings.recentLayouts)
		List(found) { item in
			let isUsed = item.id == model.settings.layout
			Button {
				model.choose(layout: item.id)
			} label: {
				HStack {
					Text(item.name).foregroundStyle(Color.primary)
					Text(item.languageName).font(.caption).foregroundStyle(Color.beside)
					Spacer()
					if let figure = model.layouts.figure(item, filter: filter, order: order) {
						Text(figure).font(.callout).monospacedDigit().foregroundStyle(Color.primary)
					}
					if isUsed { Image(systemName: "checkmark").accessibilityHidden(true) }
				}
			}
			.accessibilityAddTraits(isUsed ? .isSelected : [])
			.accessibilityIdentifier("layout-\(item.id)")
		}
		.pageFrame()
		.toolbar {
			ToolbarItem(placement: .topBarTrailing) {
				Menu {
					choices("Filtrer", model.layouts.filters, "pickFilter")
					choices("Trier", model.layouts.orders, "pickOrder")
				} label: {
					Image(systemName: filter + order > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
				}
				.accessibilityLabel("Filtrer et trier").accessibilityIdentifier("layouts-sort")
			}
		}
		.safeAreaInset(edge: .top, spacing: 0) {
			// Without it, a list that lacks a layout would not say why.
			if filter + order > 0 {
				Text("\(model.layouts.filters[filter].name) (\(found.count)) · Tri : \(model.layouts.orders[order].name.lowercased())")
					.font(.callout).frame(maxWidth: .infinity).padding(8).background(.bar)
			}
		}
		.searchable(
			text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Chercher parmi \(model.layouts.count) dispositions"
		)
		.navigationTitle("Disposition")
	}

	private func choices(_ title: String, _ choices: [LayoutList.Choice], _ id: String) -> some View {
		Picker(title, selection: .init(get: { model.settings.number(id) }, set: { model.settings[id] = .number($0) })) {
			ForEach(Array(choices.enumerated()), id: \.offset) { i, choice in Text(choice.name).tag(i) }
		}
		.pickerStyle(.inline)
	}
}
