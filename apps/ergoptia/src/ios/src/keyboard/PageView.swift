// apps/ergoptia/src/ios/src/keyboard/PageView.swift

import KeyboardCore
import UIKit

/// What a page asks of the keyboard.
@MainActor
protocol PageHost: AnyObject {
	/// The search opens or closes: the keys come back under the page, and write in it.
	func pageSearches(_ page: PageView, _ text: SearchText?)
	/// The page takes another height.
	func pageResized(_ page: PageView)
}

/// What the pages over the keys share: a search at the top, a list, and a row below it. An extension cannot give the
/// keyboard to a field of its own, so the search is a drawn field where our keys write.
class PageView: UIView {
	/// The least Apple asks for a target.
	static let target: CGFloat = 44
	static let gap: CGFloat = 6
	private static let textSize: CGFloat = 17

	weak var host: PageHost?
	let look: Look
	let body = UIView()
	private let column = UIStackView()
	private let header = UIStackView()
	private let field = UIButton(type: .system)
	private var footer: UIView?
	private let hint: String
	/// What is asked in place of the search, and what to do with the answer once Enter is pressed.
	private var question: (hint: String, answered: (String) -> Void)?
	private(set) var search: SearchText?
	/// What is searched, an empty text without a search.
	var asked: String { question == nil ? search?.text ?? "" : "" }

	/// - Parameters:
	///   - hint: What the search looks for.
	///   - buttons: What stands beside the search.
	///   - footer: What stands under the list, away during a search.
	///   - isSearched: Whether it has a search at all: a form has fields of its own.
	init(look: Look, hint: String, buttons: [UIView] = [], footer: UIView? = nil, isSearched: Bool = true) {
		(self.look, self.hint, self.footer) = (look, hint, footer)
		super.init(frame: .zero)
		backgroundColor = UIColor(look.palette.back)
		clipsToBounds = true
		header.isHidden = !isSearched
		column.axis = .vertical
		column.translatesAutoresizingMaskIntoConstraints = false
		header.spacing = PageView.gap
		header.isLayoutMarginsRelativeArrangement = true
		header.directionalLayoutMargins = .init(top: PageView.gap / 2, leading: PageView.gap, bottom: PageView.gap / 2, trailing: PageView.gap)
		field.contentHorizontalAlignment = .leading
		field.accessibilityIdentifier = "page-search"
		field.addAction(UIAction { [weak self] _ in self?.open() }, for: .touchUpInside)
		field.setContentHuggingPriority(.defaultLow, for: .horizontal)
		field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
		header.addArrangedSubview(field)
		for button in [button("xmark", Texts.Keyboard.closeSearch, id: "page-search-close") { [weak self] in self?.close() }] + buttons {
			header.addArrangedSubview(button)
		}
		for part in [header, body] + (footer.map { [$0] } ?? []) { column.addArrangedSubview(part) }
		addSubview(column)
		// The page first has no height at all, against which these must not break.
		let height = header.heightAnchor.constraint(equalToConstant: PageView.target + PageView.gap)
		let below = footer?.heightAnchor.constraint(equalToConstant: PageView.target)
		for part in [height, below] { part?.priority = .required - 1 }
		NSLayoutConstraint.activate(
			[
				column.leftAnchor.constraint(equalTo: leftAnchor), column.rightAnchor.constraint(equalTo: rightAnchor),
				column.topAnchor.constraint(equalTo: topAnchor), column.bottomAnchor.constraint(equalTo: bottomAnchor), height
			] + (below.map { [$0] } ?? []))
		showField()
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("no storyboard here") }

	/// How high the page is above the keys during a search: the search, and what it finds.
	var searchHeight: CGFloat { PageView.target + PageView.gap + foundHeight }
	/// How high what the search finds is.
	var foundHeight: CGFloat { 2 * PageView.target }
	/// The least height of the page over the keys: theirs is enough for most.
	var leastHeight: CGFloat { 0 }

	/// What is searched changed: the list shows what is found.
	func fill() {}
	/// Enter was pressed in the search: takes the first thing found.
	func entered() {}

	// ======= Search =======

	/// Asks for a short text, which our keys write where the search is; closing it changes nothing.
	/// - Parameter text: What is there at first.
	func ask(_ hint: String, _ text: String, _ answered: @escaping (String) -> Void) {
		close()
		question = (hint, answered)
		open(text)
	}

	private func open(_ first: String = "") {
		guard search == nil else { return }
		let text = SearchText()
		text.insert(first)
		text.onChange = { [weak self] _ in self?.changed() }
		text.onEnter = { [weak self, weak text] in
			guard let self, let text else { return }
			guard let question else { return entered() }
			close()
			question.answered(text.text)
		}
		search = text
		footer?.isHidden = true
		host?.pageSearches(self, text)
		changed()
	}

	func close() {
		guard search != nil else { return }
		(search, question) = (nil, nil)
		footer?.isHidden = false
		host?.pageSearches(self, nil)
		changed()
	}

	private func changed() {
		showField()
		fill()
	}

	private func showField() {
		dress(
			field, search?.shown(isLive: true) ?? hint, symbol: question == nil ? "magnifyingglass" : "pencil", isLive: search != nil)
		field.accessibilityLabel = question?.hint ?? hint
		header.arrangedSubviews[1].accessibilityLabel = question == nil ? Texts.Keyboard.closeSearch : Texts.Keyboard.changeNothing
		field.accessibilityValue = search?.text
		header.arrangedSubviews[1].isHidden = search == nil
	}

	// ======= Parts =======

	/// Draws a field where our keys write, ringed while they do.
	func dress(_ field: UIButton, _ shown: String, symbol: String? = nil, isLive: Bool) {
		let palette = look.palette
		let dress = palette.dress(.character)
		var configuration = UIButton.Configuration.filled()
		configuration.baseBackgroundColor = UIColor(dress.fill)
		configuration.background.cornerRadius = look.corner
		configuration.image = symbol.flatMap { UIImage(systemName: $0) }
		configuration.imagePadding = PageView.gap
		configuration.contentInsets = .init(top: 0, leading: PageView.gap * 2, bottom: 0, trailing: PageView.gap)
		configuration.titleLineBreakMode = .byTruncatingHead
		configuration.baseForegroundColor = UIColor(dress.ink)
		var text = AttributedString(shown)
		text.font = .systemFont(ofSize: PageView.textSize)
		configuration.attributedTitle = text
		if isLive {
			configuration.background.strokeColor = UIColor(palette.mark)
			configuration.background.strokeWidth = 2
		}
		field.configuration = configuration
	}

	/// A button of a page, drawn as those of the bar.
	func button(_ symbol: String, _ name: String, id: String, isChosen: Bool = false, _ act: @escaping () -> Void) -> UIButton {
		let button = UIButton(type: .system, primaryAction: UIAction { _ in act() })
		var configuration = isChosen ? UIButton.Configuration.filled() : .plain()
		configuration.image = UIImage(systemName: symbol)
		let dress = look.palette.dress(.shift, isActive: isChosen)
		configuration.baseBackgroundColor = UIColor(dress.fill)
		configuration.baseForegroundColor = UIColor(isChosen ? dress.ink : look.palette.inkOnBack)
		configuration.contentInsets = .zero
		configuration.background.cornerRadius = look.corner
		button.configuration = configuration
		button.accessibilityLabel = name
		button.accessibilityIdentifier = id
		if isChosen { button.accessibilityTraits.insert(.selected) }
		let width = button.widthAnchor.constraint(equalToConstant: PageView.target)
		width.priority = .required - 1
		width.isActive = true
		return button
	}

	/// Puts a view over the whole place of the list.
	func fillBody(_ view: UIView) {
		view.frame = body.bounds
		view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
		body.addSubview(view)
	}

	/// What an empty list says, away from the edges.
	func notice(_ text: String) -> UIView {
		let label = UILabel()
		label.text = text
		label.textColor = UIColor(look.palette.inkOnBack)
		label.font = .preferredFont(forTextStyle: .body)
		label.numberOfLines = 0
		label.textAlignment = .center
		label.adjustsFontSizeToFitWidth = true
		let around = UIView(frame: body.bounds)
		label.frame = around.bounds.insetBy(dx: PageView.gap * 3, dy: PageView.gap)
		label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
		around.addSubview(label)
		return around
	}
}

/// The title above a part of a list.
final class PageTitle: UICollectionReusableView {
	static let id = "title"
	static let height: CGFloat = 26
	private let label = UILabel()

	override init(frame: CGRect) {
		super.init(frame: frame)
		label.font = .systemFont(ofSize: 14, weight: .semibold)
		label.frame = bounds.insetBy(dx: PageView.gap * 2, dy: 0)
		label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
		addSubview(label)
		isAccessibilityElement = true
		accessibilityTraits = .header
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("no storyboard here") }

	func show(_ text: String, _ palette: Palette) {
		label.text = text
		label.textColor = UIColor(palette.inkOnBack)
		backgroundColor = UIColor(palette.back)
		accessibilityLabel = text
	}
}
