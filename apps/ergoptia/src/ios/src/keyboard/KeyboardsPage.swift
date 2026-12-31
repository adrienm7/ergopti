// apps/ergoptia/src/ios/src/keyboard/KeyboardsPage.swift

import KeyboardCore
import UIKit

/// The keyboards of the user over the keys: a touch changes to one, and a button leads to every layout.
final class KeyboardsPage: PageView, UITableViewDataSource, UITableViewDelegate {
	private static let cell = "keyboard"

	var onKeyboard: ((String) -> Void)?
	private let keyboards: [OwnKeyboards.Keyboard]
	private let current: String
	private let names: [String: String]
	private var items: [OwnKeyboards.Keyboard] = []
	private let table = UITableView()

	/// - Parameters:
	///   - names: How each layout is called, by its id.
	///   - onEvery: Shows every layout, for the keyboard in use.
	init(settings: Settings, names: [String: String], look: Look, onEvery: @escaping () -> Void) {
		(keyboards, current, self.names) = (settings.keyboards.all, settings.keyboard.id, names)
		// The class makes its buttons, but only once it is made.
		let every = UIButton(type: .system)
		super.init(look: look, hint: Texts.Keyboards.mine, buttons: [every])
		var configuration = UIButton.Configuration.plain()
		configuration.image = UIImage(systemName: "keyboard")
		configuration.contentInsets = .zero
		configuration.baseForegroundColor = UIColor(look.palette.inkOnBack)
		every.configuration = configuration
		every.accessibilityLabel = Texts.Keyboards.every
		every.accessibilityIdentifier = "keyboards-every"
		every.addAction(UIAction { _ in onEvery() }, for: .touchUpInside)
		let width = every.widthAnchor.constraint(equalToConstant: PageView.target)
		width.priority = .required - 1
		width.isActive = true
		table.backgroundColor = .clear
		table.separatorStyle = .none
		table.rowHeight = PageView.target
		(table.dataSource, table.delegate) = (self, self)
		table.register(UITableViewCell.self, forCellReuseIdentifier: KeyboardsPage.cell)
		table.accessibilityIdentifier = "keyboards"
		fillBody(table)
		fill()
	}

	private func title(_ keyboard: OwnKeyboards.Keyboard) -> String { keyboard.title(layout: names[keyboard.layout] ?? keyboard.layout) }

	private func said(_ keyboard: OwnKeyboards.Keyboard) -> String {
		keyboard.said(layout: names[keyboard.layout] ?? keyboard.layout, languages: Settings.names(of: keyboard))
	}

	override func fill() {
		items = asked.isEmpty ? keyboards : keyboards.filter { said($0).localizedStandardContains(asked) }
		table.backgroundView = items.isEmpty ? notice(Texts.Keyboards.notFound) : nil
		table.reloadData()
	}

	override func entered() { if let first = items.first { onKeyboard?(first.id) } }

	func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }

	func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = tableView.dequeueReusableCell(withIdentifier: KeyboardsPage.cell, for: indexPath)
		let keyboard = items[indexPath.row]
		let isChosen = keyboard.id == current
		let dress = look.palette.dress(.shift, isActive: isChosen)
		var content = UIListContentConfiguration.cell()
		content.text = title(keyboard)
		content.textProperties.color = UIColor(isChosen ? dress.ink : look.palette.inkOnBack)
		content.textProperties.adjustsFontSizeToFitWidth = true
		if isChosen {
			content.image = UIImage(systemName: "checkmark")
			content.imageProperties.tintColor = content.textProperties.color
		}
		var background = UIBackgroundConfiguration.clear()
		background.backgroundColor = isChosen ? UIColor(dress.fill) : .clear
		background.cornerRadius = look.corner
		(cell.backgroundConfiguration, cell.contentConfiguration) = (background, content)
		cell.accessibilityLabel = isChosen ? Texts.Keyboards.usedSaid.with("keyboard", said(keyboard)) : said(keyboard)
		cell.accessibilityTraits = isChosen ? [.button, .selected] : .button
		cell.accessibilityIdentifier = "keyboard-\(keyboard.id)"
		return cell
	}

	func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: false)
		onKeyboard?(items[indexPath.row].id)
	}
}
