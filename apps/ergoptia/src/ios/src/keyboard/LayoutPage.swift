// apps/ergoptia/src/ios/src/keyboard/LayoutPage.swift

import KeyboardCore
import UIKit

/// The list of layouts over the keys: one line to search, filter and sort, another that says what is kept and in which
/// order when that is not the usual, then as many layouts as fit.
final class LayoutPage: PageView, UITableViewDataSource, UITableViewDelegate {
	private static let cell = "layout"
	/// The share of the screen the list may take: it holds hundreds of layouts.
	private static let tall: CGFloat = 0.6
	private static let foundRows: CGFloat = 3

	/// A menu drawn in place of the list: iOS lets a keyboard draw nothing outside itself.
	private enum Menu {
		case filters, orders
	}

	var onLayout: ((String) -> Void)?
	/// Keeps the filter and the order chosen.
	var onChoice: ((_ id: String, _ place: Int) -> Void)?
	private let list: LayoutList
	private let current: String
	private let recent: [String]
	private var filter: Int
	private var order: Int
	private var items: [LayoutList.Item] = []
	private var menu: Menu? { didSet { fill() } }
	private let table = UITableView()
	private let state = UILabel()
	private let stateRow = UIStackView()
	private let filterButton = UIButton(type: .system)
	private let orderButton = UIButton(type: .system)

	/// - Parameters:
	///   - current: The layout in use.
	///   - settings: Where the filter and the order chosen last are.
	init(list: LayoutList, current: String, settings: Settings, look: Look) {
		(self.list, self.current, recent) = (list, current, settings.recentLayouts)
		(filter, order) = (settings.number("pickFilter"), settings.number("pickOrder"))
		super.init(look: look, hint: "Nom, langue", buttons: [filterButton, orderButton])
		dress(filterButton, "line.3.horizontal.decrease", id: "layout-filter", .filters)
		dress(orderButton, "arrow.up.arrow.down", id: "layout-order", .orders)
		state.font = .systemFont(ofSize: 15)
		state.textColor = UIColor(look.palette.inkOnBack)
		state.adjustsFontSizeToFitWidth = true
		stateRow.isLayoutMarginsRelativeArrangement = true
		stateRow.directionalLayoutMargins = .init(top: 0, leading: PageView.gap * 2, bottom: 0, trailing: PageView.gap)
		stateRow.addArrangedSubview(state)
		stateRow.addArrangedSubview(
			button("xmark", "Tout afficher, les récentes d’abord", id: "layout-all") { [weak self] in
				guard let self else { return }
				(filter, order) = (0, 0)
				onChoice?("pickFilter", 0)
				onChoice?("pickOrder", 0)
				menu = nil
			})
		table.backgroundColor = .clear
		table.separatorStyle = .none
		table.rowHeight = PageView.target
		table.dataSource = self
		table.delegate = self
		table.register(UITableViewCell.self, forCellReuseIdentifier: LayoutPage.cell)
		table.accessibilityIdentifier = "layouts"
		let column = UIStackView(arrangedSubviews: [stateRow, table])
		column.axis = .vertical
		fillBody(column)
		let height = stateRow.heightAnchor.constraint(equalToConstant: PageView.target)
		height.priority = .required - 1
		height.isActive = true
		fill()
	}

	override var foundHeight: CGFloat { LayoutPage.foundRows * PageView.target }
	override var leastHeight: CGFloat { UIScreen.main.bounds.height * LayoutPage.tall }

	private func dress(_ button: UIButton, _ symbol: String, id: String, _ menu: Menu) {
		var configuration = UIButton.Configuration.plain()
		configuration.image = UIImage(systemName: symbol)
		configuration.contentInsets = .zero
		configuration.background.cornerRadius = look.corner
		button.configuration = configuration
		button.accessibilityIdentifier = id
		button.addAction(UIAction { [weak self] _ in self?.menu = self?.menu == menu ? nil : menu }, for: .touchUpInside)
		let width = button.widthAnchor.constraint(equalToConstant: PageView.target)
		width.priority = .required - 1
		width.isActive = true
	}

	/// Tells on a button whether something was chosen behind it.
	private func show(_ button: UIButton, _ name: String, isChosen: Bool) {
		let dress = look.palette.dress(.shift, isActive: isChosen)
		button.configuration?.background.backgroundColor = isChosen ? UIColor(dress.fill) : .clear
		button.configuration?.baseForegroundColor = UIColor(isChosen ? dress.ink : look.palette.inkOnBack)
		button.accessibilityLabel = name
	}

	override func fill() {
		items = list.found(asked, filter: filter, order: order, recent: recent)
		let (filters, orders) = (list.filters, list.orders)
		show(filterButton, "Filtrer : \(filters[filter].name)", isChosen: filter > 0)
		show(orderButton, "Trier : \(orders[order].name)", isChosen: order > 0)
		state.text = [
			filter > 0 ? "\(filters[filter].name) (\(items.count))" : nil, order > 0 ? "Tri : \(orders[order].name.lowercased())" : nil
		].compactMap { $0 }.joined(separator: " · ")
		// Above the keys every line is a result; the two buttons still tell that something is chosen.
		stateRow.isHidden = (filter == 0 && order == 0) || search != nil || menu != nil
		table.backgroundView = items.isEmpty && menu == nil ? notice("Aucune disposition ne correspond") : nil
		table.reloadData()
		table.contentOffset = .zero
	}

	/// Chooses the first layout found.
	override func entered() { if let first = items.first { onLayout?(first.id) } }

	// ======= List =======

	private var choices: [LayoutList.Choice] { menu == .filters ? list.filters : list.orders }

	func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { menu == nil ? items.count : choices.count }

	func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = tableView.dequeueReusableCell(withIdentifier: LayoutPage.cell, for: indexPath)
		var content = UIListContentConfiguration.valueCell()
		let isChosen: Bool
		if menu != nil {
			let choice = choices[indexPath.row]
			isChosen = indexPath.row == (menu == .filters ? filter : order)
			(content.text, content.secondaryText) = (choice.name, choice.help)
			content.prefersSideBySideTextAndSecondaryText = false
		} else {
			let item = items[indexPath.row]
			isChosen = item.id == current
			content.text = item.name
			content.secondaryText = [item.languageName, list.figure(item, filter: filter, order: order)].compactMap { $0 }
				.joined(separator: "  ")
		}
		let dress = look.palette.dress(.shift, isActive: isChosen)
		content.textProperties.color = UIColor(isChosen ? dress.ink : look.palette.inkOnBack)
		content.secondaryTextProperties.color = content.textProperties.color
		content.textProperties.adjustsFontSizeToFitWidth = true
		if isChosen {
			content.image = UIImage(systemName: "checkmark")
			content.imageProperties.tintColor = content.textProperties.color
		}
		var background = UIBackgroundConfiguration.clear()
		background.backgroundColor = isChosen ? UIColor(dress.fill) : .clear
		background.cornerRadius = look.corner
		cell.backgroundConfiguration = background
		cell.contentConfiguration = content
		cell.accessibilityTraits = isChosen ? [.button, .selected] : .button
		cell.accessibilityIdentifier = menu == nil ? "pick-\(items[indexPath.row].id)" : "choice-\(indexPath.row)"
		return cell
	}

	func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: false)
		guard let menu else { return onLayout?(items[indexPath.row].id) ?? () }
		if menu == .filters { filter = indexPath.row } else { order = indexPath.row }
		onChoice?(menu == .filters ? "pickFilter" : "pickOrder", indexPath.row)
		self.menu = nil
	}
}
