// apps/ergoptia/src/ios/src/keyboard/ClipPage.swift

import UIKit

/// The page of copied texts: a tap writes one, a slide to the left forgets it.
final class ClipPage: UIView, UITableViewDataSource, UITableViewDelegate {
	private static let cell = "clip"
	private static let lines = 2

	var onClip: ((String) -> Void)?
	var onForget: ((Int) -> Void)?
	private var clips: [String]
	private let table = UITableView()
	private let ink: UIColor

	/// - Parameter notice: What to say when there is nothing to show, for instance that iOS asks for full access.
	init(clips: [String], notice: String, look: Look) {
		self.clips = clips
		ink = UIColor(look.palette.ink)
		super.init(frame: .zero)
		table.backgroundColor = .clear
		table.register(UITableViewCell.self, forCellReuseIdentifier: ClipPage.cell)
		table.dataSource = self
		table.delegate = self
		table.frame = bounds
		table.autoresizingMask = [.flexibleWidth, .flexibleHeight]
		table.accessibilityIdentifier = "clips"
		addSubview(table)
		if clips.isEmpty { table.backgroundView = label(notice) }
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("no storyboard here") }

	private func label(_ text: String) -> UILabel {
		let label = UILabel()
		label.text = text
		label.textColor = ink
		label.font = .preferredFont(forTextStyle: .body)
		label.numberOfLines = 0
		label.textAlignment = .center
		return label
	}

	func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { clips.count }

	func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = tableView.dequeueReusableCell(withIdentifier: ClipPage.cell, for: indexPath)
		var content = cell.defaultContentConfiguration()
		content.text = clips[indexPath.row]
		content.textProperties.color = ink
		content.textProperties.numberOfLines = ClipPage.lines
		cell.contentConfiguration = content
		cell.backgroundColor = .clear
		return cell
	}

	func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: false)
		onClip?(clips[indexPath.row])
	}

	func tableView(
		_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath
	) {
		guard editingStyle == .delete else { return }
		clips.remove(at: indexPath.row)
		tableView.deleteRows(at: [indexPath], with: .automatic)
		onForget?(indexPath.row)
	}
}
