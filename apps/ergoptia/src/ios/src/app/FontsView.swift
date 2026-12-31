// apps/ergoptia/src/ios/src/app/FontsView.swift

import KeyboardCore
import SwiftUI
import UniformTypeIdentifiers

/// The choice of the font of the keys: each is seen on a few keys, with what it is for and who drew it.
struct FontsView: View {
	let row: SettingsCatalog.Row
	@EnvironmentObject private var model: AppModel
	@Environment(\.colorScheme) private var scheme
	@State private var isImporting = false

	/// One line of the list.
	private struct Line: Identifiable {
		let id, name, help: String
	}

	private var offered: [Line] {
		row.choices.compactMap { choice in
			guard case .text(let id) = choice.value else { return nil }
			let carried = KeyFonts.carried.first { $0.id == id }
			return Line(id: id, name: choice.name, help: carried.map { "\($0.help)\n\($0.credit), \($0.license)" } ?? "")
		}
	}

	/// How the font in force is called.
	static func name(_ row: SettingsCatalog.Row, _ id: String) -> String {
		switch KeyFont(id, carried: KeyFonts.carried) {
		case .own: Texts.Fonts.own
		case .phone(let family): family
		default: row.choices.first { $0.value == .text(id) }?.name ?? ""
		}
	}

	var body: some View {
		List {
			Section { ForEach(offered) { line($0) } }
			Section {
				if model.settings.text(row.id) == KeyFont.ownId { line(Line(id: KeyFont.ownId, name: Texts.Fonts.own, help: "")) }
				Button(Texts.Fonts.browse) { isImporting = true }.accessibilityIdentifier("font-file")
			}
			Section(Texts.Fonts.phone) {
				ForEach(KeyFonts.phone, id: \.self) { line(Line(id: KeyFont.id(ofPhone: $0), name: $0, help: "")) }
			}
		}
		.pageFrame()
		.navigationTitle(row.label)
		.navigationBarTitleDisplayMode(.inline)
		.fileImporter(isPresented: $isImporting, allowedContentTypes: [.font]) { result in
			do {
				try KeyFonts.keep(try result.get())
				model.settings[row.id] = .text(KeyFont.ownId)
			} catch { model.problem = Texts.Fonts.refused }
		}
	}

	private func line(_ line: Line) -> some View {
		let isChosen = model.settings.text(row.id) == line.id
		return Button {
			model.settings[row.id] = .text(line.id)
		} label: {
			HStack {
				VStack(alignment: .leading) {
					Text(line.name).foregroundStyle(Color.primary)
					keys(line.id)
					if !line.help.isEmpty { Text(line.help).font(.footnote).foregroundStyle(Color.beside) }
				}
				Spacer()
				if isChosen { Image(systemName: "checkmark") }
			}
		}
		.accessibilityLabel(line.help.isEmpty ? line.name : "\(line.name), \(line.help)")
		.accessibilityAddTraits(isChosen ? .isSelected : [])
		.accessibilityIdentifier("font-\(line.id)")
	}

	/// A few keys of the theme in use, written with this font: a drawing, which a screen reader does not read.
	private func keys(_ id: String) -> some View {
		let palette = Palette(model.settings, isDark: scheme == .dark, needsStrongEdge: false)
		let dress = palette.dress(.character)
		let font = KeyFonts.font(id, size: CGFloat(Tuning.Fonts.text), isHeavy: model.settings.flag("heavy"))
		return HStack(spacing: CGFloat(Tuning.Fonts.gap)) {
			ForEach(Texts.Fonts.shown, id: \.self) { letter in
				Text(letter).font(Font(font as CTFont)).foregroundStyle(Color(UIColor(dress.ink)))
					.frame(width: CGFloat(Tuning.Fonts.wide), height: CGFloat(Tuning.Fonts.high))
					.background(Color(UIColor(dress.fill)), in: RoundedRectangle(cornerRadius: CGFloat(Tuning.Fonts.round)))
			}
		}
		.accessibilityHidden(true)
	}
}
