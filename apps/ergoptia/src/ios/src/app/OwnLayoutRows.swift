// apps/ergoptia/src/ios/src/app/OwnLayoutRows.swift

import KeyboardCore
import SwiftUI

/// A line with what it does under it.
private struct HelpedRow: View {
	let title: String
	let help: String
	var value = ""

	var body: some View {
		HStack {
			VStack(alignment: .leading) {
				Text(title).foregroundStyle(Color.primary)
				if !help.isEmpty { Text(help).font(.caption).foregroundStyle(Color.beside) }
			}
			Spacer()
			if !value.isEmpty { Text(value).foregroundStyle(Color.beside) }
		}
	}
}

/// The two lines that bring a layout and change the one in use.
struct OwnLayoutRows: View {
	@EnvironmentObject private var model: AppModel

	var body: some View {
		Button { model.bringLayout() } label: {
			HelpedRow(title: Texts.OwnLayouts.bring, help: Texts.OwnLayouts.bringHelp)
		}
		.accessibilityIdentifier("layout-add")
		// The big keys and the boards of signals are drawn apart: a page of keys would show none of them.
		if let now = try? Store.layout(model.settings.layout), now.big == nil {
			Button { model.changeLayout(now.id) } label: {
				HelpedRow(
					title: Texts.OwnLayouts.change, help: Store.isOwn(now.id) ? Texts.OwnLayouts.changeHelp : Texts.OwnLayouts.changeCopyHelp)
			}
			.accessibilityIdentifier("layout-change")
			Button { model.copy(layout: now.id) } label: {
				HelpedRow(title: Texts.OwnLayouts.copyNow, help: Texts.OwnLayouts.copyNowHelp)
			}
			.accessibilityIdentifier("layout-copy")
		}
	}
}

/// The layouts of the user, for who has some, with everything that can be done to one.
struct OwnLayoutsSection: View {
	@EnvironmentObject private var model: AppModel
	@State private var managed: LayoutItem?
	@State private var renamed: LayoutItem?
	@State private var name = ""

	/// Whether a dialog is open, which closes with what it is about.
	private func isOpen(_ item: Binding<LayoutItem?>) -> Binding<Bool> {
		.init(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
	}

	/// Its language, and the layout it was made from.
	private func about(_ item: LayoutItem) -> String {
		let language = item.language.isEmpty ? nil : LayoutList.name(ofLanguage: item.language)
		let origin = model.origin(of: item.id).map { Texts.OwnLayouts.origin.with("name", $0.name) }
		return [language, origin].compactMap { $0 }.joined(separator: " · ")
	}

	var body: some View {
		let own = model.ownLayouts
		if !own.isEmpty {
			Section {
				ForEach(own) { item in
					Button { managed = item } label: {
						HelpedRow(
							title: item.name, help: about(item),
							value: item.id == model.settings.layout ? Texts.OwnLayouts.now : "")
					}
					.accessibilityIdentifier("own-layout-\(item.id)")
				}
			} header: {
				Text(Texts.OwnLayouts.mine).aroundRows()
			}
			.confirmationDialog(managed?.name ?? "", isPresented: isOpen($managed), titleVisibility: .visible, presenting: managed, actions: actions)
			.alert(Texts.OwnLayouts.name, isPresented: isOpen($renamed), presenting: renamed) { item in
				TextField(Texts.OwnLayouts.name, text: $name)
				Button(Texts.OwnLayouts.cancel, role: .cancel) {}
				Button(Texts.OwnLayouts.name) { rename(item) }
			} message: { _ in
				Text(Texts.OwnLayouts.nameHelp)
			}
		}
	}

	@ViewBuilder
	private func actions(_ item: LayoutItem) -> some View {
		if item.id != model.settings.layout { Button(Texts.OwnLayouts.use) { model.settings.layout = item.id } }
		Button(Texts.OwnLayouts.edit) { model.changeLayout(item.id) }
		Button(Texts.OwnLayouts.name) {
			name = item.name
			renamed = item
		}
		Button(Texts.OwnLayouts.copy) { model.copy(layout: item.id) }
		Button(Texts.OwnLayouts.export) { model.changeLayout(item.id, isExport: true) }
		Button(Texts.OwnLayouts.remove, role: .destructive) { model.remove(layout: item.id) }
		Button(Texts.OwnLayouts.cancel, role: .cancel) {}
	}

	private func rename(_ item: LayoutItem) {
		if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { model.problem = Texts.OwnLayouts.nameless }
		else if model.isTaken(name, except: item.id) { model.problem = Texts.OwnLayouts.taken }
		else { model.rename(layout: item.id, name) }
	}
}
