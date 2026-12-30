// apps/ergoptia/src/ios/src/app/LayoutsView.swift

import KeyboardCore
import SwiftUI
import UniformTypeIdentifiers

/// Every layout of the library, to search, to filter and to sort.
struct LayoutsView: View {
	@EnvironmentObject private var model: AppModel
	@EnvironmentObject private var downloads: LanguageDownloads
	@State private var search = ""
	@State private var isAdding = false
	@AppStorage("layoutFilter") private var filter = LayoutList.Filter.all
	/// The place of the order among all of them.
	@AppStorage("layoutOrder") private var orderPlace = 0

	private var order: LayoutList.Order { LayoutList.Order.all.indices.contains(orderPlace) ? LayoutList.Order.all[orderPlace] : .recent }

	private var found: [LayoutItem] {
		let language = Locale.current.language.languageCode?.identifier
		return LayoutList(model.layouts, scores: model.scores, recent: model.settings.recentLayouts, language: language)
			.found(search, filter, order)
	}

	/// What the filter and the order chosen are, or nil when both are the usual ones.
	private func state(_ count: Int) -> String? {
		let parts = [
			filter == .all ? nil : "\(filter.name) (\(count))", order == .recent ? nil : "Tri : \(order.title.localizedLowercase)"
		].compactMap { $0 }
		return parts.isEmpty ? nil : parts.joined(separator: " · ")
	}

	/// What stands under the name: the measure the list is sorted by comes first.
	private func details(_ item: LayoutItem) -> String {
		var parts = [LayoutList.name(ofLanguage: item.language), item.source]
		if case .measure(let measure) = order { parts.insert(model.scores.figure(item.id, measure, in: filter.language), at: 0) }
		return parts.filter { !$0.isEmpty }.joined(separator: " · ")
	}

	var body: some View {
		let found = found
		List {
			if let state = state(found.count) {
				HStack {
					Text(state)
					Spacer()
					Button {
						(filter, orderPlace) = (.all, 0)
					} label: {
						Image(systemName: "xmark.circle.fill")
					}
					.accessibilityLabel("Tout afficher, les récentes d’abord")
					.accessibilityIdentifier("layouts-reset")
				}
			}
			Section {
				NavigationLink { KeysView(layout: model.settings.layout) } label: { Text("Changer des touches de « \(model.layoutName) »") }
					.accessibilityIdentifier("layout-keys")
				Button("Ajouter une disposition (.keylayout ou .json)") { isAdding = true }.accessibilityIdentifier("layout-add")
			}
			if found.isEmpty { Text("Aucune disposition ne correspond.") }
			ForEach(found, content: row)
			if let status = downloads.status("layouts.all") {
				Text(downloads.texts.layoutsCome(status)).font(.caption).foregroundStyle(Color.beside).accessibilityIdentifier("layouts-coming")
			}
		}
		.pageFrame()
		.toolbar {
			ToolbarItemGroup(placement: .primaryAction) {
				menu("Filtrer", "line.3.horizontal.decrease.circle", isUsual: filter == .all, id: "layouts-filter") {
					ForEach(LayoutList.Filter.allCases, id: \.self) { each in
						choice(each.name, each.help, isChosen: each == filter) { filter = each }
					}
				}
				menu("Trier", "arrow.up.arrow.down.circle", isUsual: order == .recent, id: "layouts-sort") {
					ForEach(Array(LayoutList.Order.all.enumerated()), id: \.offset) { place, each in
						choice(each.title, each.help, isChosen: each == order) { orderPlace = place }
					}
				}
			}
		}
		.searchable(
			text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Chercher parmi \(model.layouts.count) dispositions"
		)
		.navigationTitle("Disposition")
		// iOS knows no kind of file for a layout of macOS: any may be chosen, and what is none is refused.
		.fileImporter(isPresented: $isAdding, allowedContentTypes: [.item]) { result in
			do {
				let file = try result.get()
				let isOpen = file.startAccessingSecurityScopedResource()
				defer { if isOpen { file.stopAccessingSecurityScopedResource() } }
				model.add(layout: try Data(contentsOf: file))
			} catch { model.problem = "Fichier non lu : \(error.localizedDescription)" }
		}
	}

	private func row(_ item: LayoutItem) -> some View {
		Button {
			model.settings.layout = item.id
		} label: {
			HStack {
				VStack(alignment: .leading) {
					Text(item.name).foregroundStyle(Color.primary)
					Text(details(item)).font(.caption).foregroundStyle(Color.beside)
				}
				Spacer()
				if item.id == model.settings.layout { Image(systemName: "checkmark").accessibilityLabel("Utilisée") }
			}
		}
		.accessibilityIdentifier("layout-\(item.id)")
		.swipeActions {
			if Store.isOwn(item.id) { Button("Retirer", role: .destructive) { model.remove(layout: item.id) } }
		}
		.contextMenu {
			// A layout held tells its measures.
			ForEach(LayoutScores.Measure.allCases, id: \.self) { measure in
				Text("\(measure.name) : \(model.scores.figure(item.id, measure, in: filter.language))")
			}
		}
	}

	/// A name with what it means under it: a menu of iOS shows two texts and a picture so.
	private func choice(_ name: String, _ help: String?, isChosen: Bool, _ choose: @escaping () -> Void) -> some View {
		Button(action: choose) {
			Text(name)
			if let help { Text(help) }
			if isChosen { Image(systemName: "checkmark") }
		}
		.accessibilityAddTraits(isChosen ? .isSelected : [])
	}

	/// A menu of the top bar, whose sign is filled once it changes the list.
	private func menu(
		_ title: String, _ symbol: String, isUsual: Bool, id: String, @ViewBuilder _ content: () -> some View
	) -> some View {
		Menu(content: content) { Label(title, systemImage: isUsual ? symbol : "\(symbol).fill") }.accessibilityIdentifier(id)
	}
}
