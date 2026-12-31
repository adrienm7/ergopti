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
	/// The least height of a layout: two lines of text and the air around them.
	private static let line = CGFloat(Tuning.Lists.line)
	private static let mark = UIImage(systemName: "checkmark")

	/// A menu drawn in place of the list: iOS lets a keyboard draw nothing outside itself.
	private enum Menu {
		case filters, orders
	}

	var onLayout: ((String) -> Void)?
	/// Keeps the filter and the order chosen.
	var onChoice: ((_ id: String, _ place: Int) -> Void)?
	private let list: LayoutList
	private let scores: LayoutScores
	private let current: String
	/// The places of what is chosen, which the settings of both phones keep.
	private var filterPlace: Int
	private var orderPlace: Int
	private var filter: LayoutList.Filter { LayoutList.Filter.allCases[filterPlace] }
	private var order: LayoutList.Order { LayoutList.Order.all[orderPlace] }
	private var groups: [LayoutList.Group] = []
	private var count: Int { groups.reduce(0) { $0 + $1.items.count } }
	private var menu: Menu? { didSet { fill() } }
	private let table = UITableView()
	private let state = UILabel()
	private let stateRow = UIStackView()
	private let filterButton = UIButton(type: .system)
	private let orderButton = UIButton(type: .system)

	/// - Parameters:
	///   - current: The layout in use.
	///   - settings: Where the filter and the order chosen last are.
	init(items: [LayoutItem], scores: LayoutScores, current: String, settings: Settings, look: Look) {
		(self.scores, self.current) = (scores, current)
		list = LayoutList(
			items, scores: scores, recent: settings.recentLayouts, language: Locale.current.language.languageCode?.identifier)
		(filterPlace, orderPlace) = (settings.number("pickFilter"), settings.number("pickOrder"))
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
				(filterPlace, orderPlace) = (0, 0)
				onChoice?("pickFilter", 0)
				onChoice?("pickOrder", 0)
				menu = nil
			})
		table.backgroundColor = .clear
		table.separatorStyle = .none
		table.rowHeight = UITableView.automaticDimension
		table.estimatedRowHeight = LayoutPage.line
		table.cellLayoutMarginsFollowReadableWidth = true
		table.sectionHeaderTopPadding = 0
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

	override var foundHeight: CGFloat { LayoutPage.foundRows * LayoutPage.line }
	override var leastHeight: CGFloat { screen.height * LayoutPage.tall }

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
		groups = list.groups(asked, filter, order, current: current)
		show(filterButton, "Filtrer : \(filter.name)", isChosen: filter != .all)
		show(orderButton, "Trier : \(order.title)", isChosen: order != .recent)
		state.text = [
			filter == .all ? nil : "\(filter.name) (\(count))", order == .recent ? nil : "Tri : \(order.title.localizedLowercase)"
		].compactMap { $0 }.joined(separator: " · ")
		// Above the keys every line is a result; the two buttons still tell that something is chosen.
		stateRow.isHidden = (filter == .all && order == .recent) || search != nil || menu != nil
		table.backgroundView = groups.isEmpty && menu == nil ? notice("Aucune disposition ne correspond") : nil
		table.reloadData()
		table.contentOffset = .zero
	}

	/// Chooses the first layout found.
	override func entered() { if let first = groups.first?.items.first { onLayout?(first.id) } }

	// ======= List =======

	/// The lines of the menu shown, each with what it means.
	private var choices: [(name: String, help: String?)] {
		menu == .filters
			? LayoutList.Filter.allCases.map { (name: $0.name, help: $0.help) }
			: LayoutList.Order.all.map { (name: $0.title, help: Optional($0.help)) }
	}

	/// What stands under a layout: its language, or what a way of typing is, then the measure that sorts the list.
	private func details(_ item: LayoutItem) -> String {
		let name = item.language.isEmpty ? item.source : LayoutList.name(ofLanguage: item.language)
		let language = item.isBig ? "\(name) · \(item.source)" : name
		guard case .measure(let measure) = order else { return language }
		return "\(language) · \(scores.figure(item.id, measure, in: filter.language))"
	}

	func numberOfSections(in tableView: UITableView) -> Int { menu == nil ? groups.count : 1 }

	func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		menu == nil ? groups[section].items.count : choices.count
	}

	func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
		menu == nil && !groups[section].title.isEmpty ? UITableView.automaticDimension : 0
	}

	func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
		guard menu == nil, !groups[section].title.isEmpty else { return nil }
		let view = UITableViewHeaderFooterView(reuseIdentifier: nil)
		var content = UIListContentConfiguration.plainHeader()
		content.text = groups[section].title
		content.textProperties.color = UIColor(look.palette.inkOnBack)
		view.contentConfiguration = content
		// The names pass under it.
		view.backgroundConfiguration = .clear()
		view.backgroundConfiguration?.backgroundColor = UIColor(look.palette.back)
		return view
	}

	func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = tableView.dequeueReusableCell(withIdentifier: LayoutPage.cell, for: indexPath)
		var content = UIListContentConfiguration.subtitleCell()
		let isChosen: Bool
		if menu != nil {
			let choice = choices[indexPath.row]
			isChosen = indexPath.row == (menu == .filters ? filterPlace : orderPlace)
			(content.text, content.secondaryText) = (choice.name, choice.help)
		} else {
			let item = groups[indexPath.section].items[indexPath.row]
			isChosen = item.id == current
			content.text = item.name
			content.secondaryText = details(item)
		}
		let dress = look.palette.dress(.shift, isActive: isChosen)
		content.textProperties.color = UIColor(isChosen ? dress.ink : look.palette.inkOnBack)
		content.secondaryTextProperties.color = content.textProperties.color
		content.textProperties.numberOfLines = 0
		content.secondaryTextProperties.numberOfLines = 0
		// Its place is kept, so that nothing moves from one line to the next.
		let mark = UIImageView(image: LayoutPage.mark)
		mark.tintColor = isChosen ? content.textProperties.color : .clear
		cell.accessoryView = mark
		var background = UIBackgroundConfiguration.clear()
		background.backgroundColor = isChosen ? UIColor(dress.fill) : .clear
		background.cornerRadius = look.corner
		cell.backgroundConfiguration = background
		cell.contentConfiguration = content
		cell.accessibilityTraits = isChosen ? [.button, .selected] : .button
		cell.accessibilityIdentifier = menu == nil ? "pick-\(groups[indexPath.section].items[indexPath.row].id)" : "choice-\(indexPath.row)"
		return cell
	}

	func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: false)
		guard let menu else { return onLayout?(groups[indexPath.section].items[indexPath.row].id) ?? () }
		if menu == .filters { filterPlace = indexPath.row } else { orderPlace = indexPath.row }
		onChoice?(menu == .filters ? "pickFilter" : "pickOrder", indexPath.row)
		self.menu = nil
	}
}
