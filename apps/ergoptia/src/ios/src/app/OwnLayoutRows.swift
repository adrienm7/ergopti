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
		}
	}
}

/// The layouts of the user, for who has some, with everything that can be done to one.
struct OwnLayoutsSection: View {
	@EnvironmentObject private var model: AppModel
	@State private var managed: LayoutItem?
	@State private var renamed: LayoutItem?
	@State private var removed: LayoutItem?
	@State private var name = ""

	/// Whether a dialog is open, which closes with what it is about.
	private func isOpen(_ item: Binding<LayoutItem?>) -> Binding<Bool> {
		.init(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
	}

	var body: some View {
		let own = model.ownLayouts
		if !own.isEmpty {
			Section {
				ForEach(own) { item in
					Button { managed = item } label: {
						HelpedRow(
							title: item.name, help: item.language.isEmpty ? "" : LayoutList.name(ofLanguage: item.language),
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
			.alert(Texts.OwnLayouts.remove, isPresented: isOpen($removed), presenting: removed) { item in
				Button(Texts.OwnLayouts.cancel, role: .cancel) {}
				Button(Texts.OwnLayouts.remove, role: .destructive) { model.remove(layout: item.id) }
			} message: { item in
				let other = model.layouts.first { $0.id == Settings.usualLayout }?.name ?? ""
				Text(Texts.OwnLayouts.removeAsk.with("name", item.name).with("other", other))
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
		Button(Texts.OwnLayouts.remove, role: .destructive) { removed = item }
		Button(Texts.OwnLayouts.cancel, role: .cancel) {}
	}

	private func rename(_ item: LayoutItem) {
		if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { model.problem = Texts.OwnLayouts.nameless }
		else if model.isTaken(name, except: item.id) { model.problem = Texts.OwnLayouts.taken }
		else { model.rename(layout: item.id, name) }
	}
}
