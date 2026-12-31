// apps/ergoptia/src/ios/src/keyboard/ClipOrder.swift

import KeyboardCore
import UIKit

/// The pinned copies as lines the user drags by their handle, or moves with two arrows for who cannot drag.
final class ClipOrder: UITableView, UITableViewDataSource, UITableViewDelegate {
	private static let id = "line"

	/// What a line shows: the name of the copy, or what it is.
	struct Line {
		let id: String
		let text: String
	}

	/// A line took another place.
	var onMove: ((_ id: String, _ place: Int) -> Void)?
	private var lines: [Line]
	private let look: Look

	init(_ lines: [Line], look: Look) {
		(self.lines, self.look) = (lines, look)
		super.init(frame: .zero, style: .plain)
		backgroundColor = UIColor(look.palette.back)
		separatorStyle = .none
		rowHeight = PageView.target + PageView.gap
		register(UITableViewCell.self, forCellReuseIdentifier: ClipOrder.id)
		(dataSource, delegate) = (self, self)
		accessibilityIdentifier = "clip-order"
		setEditing(true, animated: false)
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("no storyboard here") }

	private func move(_ id: String, by step: Int) {
		guard let from = lines.firstIndex(where: { $0.id == id }), lines.indices.contains(from + step) else { return }
		moved(from, to: from + step)
		moveRow(at: IndexPath(row: from, section: 0), to: IndexPath(row: from + step, section: 0))
	}

	private func moved(_ from: Int, to place: Int) {
		let line = lines.remove(at: from)
		lines.insert(line, at: place)
		onMove?(line.id, place)
	}

	/// The two arrows of a line.
	private func arrows(_ line: Line, _ ink: UIColor) -> UIView {
		let row = UIStackView(frame: CGRect(x: 0, y: 0, width: 2 * PageView.target, height: PageView.target))
		row.distribution = .fillEqually
		for (symbol, name, id, step) in [("chevron.up", "Monter", "clip-up", -1), ("chevron.down", "Descendre", "clip-down", 1)] {
			var configuration = UIButton.Configuration.plain()
			configuration.image = UIImage(systemName: symbol)
			configuration.contentInsets = .zero
			configuration.baseForegroundColor = ink
			let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in self?.move(line.id, by: step) })
			button.accessibilityLabel = "\(name) : \(line.text)"
			button.accessibilityIdentifier = id
			row.addArrangedSubview(button)
		}
		return row
	}

	// ======= List =======

	func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { lines.count }

	func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = tableView.dequeueReusableCell(withIdentifier: ClipOrder.id, for: indexPath)
		let (line, dress) = (lines[indexPath.row], look.palette.dress(.character))
		var content = cell.defaultContentConfiguration()
		content.text = line.text
		content.textProperties.color = UIColor(dress.ink)
		content.textProperties.numberOfLines = 1
		cell.contentConfiguration = content
		var ground = UIBackgroundConfiguration.clear()
		ground.backgroundColor = UIColor(dress.fill)
		ground.cornerRadius = look.corner
		ground.backgroundInsets = .init(top: PageView.gap / 2, leading: PageView.gap, bottom: PageView.gap / 2, trailing: PageView.gap)
		if let edge = look.palette.edge(of: dress.fill) { (ground.strokeColor, ground.strokeWidth) = (UIColor(edge), look.edgeWidth) }
		cell.backgroundConfiguration = ground
		// The handle of iOS takes the light or dark look of its line.
		cell.overrideUserInterfaceStyle = look.palette.isDark ? .dark : .light
		cell.editingAccessoryView = arrows(line, UIColor(dress.ink))
		cell.showsReorderControl = true
		return cell
	}

	func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool { true }

	func tableView(_ tableView: UITableView, moveRowAt from: IndexPath, to place: IndexPath) { moved(from.row, to: place.row) }

	func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle { .none }

	func tableView(_ tableView: UITableView, shouldIndentWhileEditingRowAt indexPath: IndexPath) -> Bool { false }
}
