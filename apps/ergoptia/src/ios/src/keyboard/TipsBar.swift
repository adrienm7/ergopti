// apps/ergoptia/src/ios/src/keyboard/TipsBar.swift

import KeyboardCore
import UIKit

/// What the keyboard offers above the keys, or its buttons when it has nothing to offer.
final class TipsBar: UIView {
	static let height: CGFloat = 44
	private static let inset: CGFloat = 6
	private static let textSize: CGFloat = 17
	private static let buttons: [KeyKind] = [.emoji, .clips, .undo, .hide]
	/// Under a page of emojis or of copied texts, the keys are away: what is still needed stands here.
	private static let pageButtons: [KeyKind] = [.page, .emoji, .clips, .space, .back]

	/// Whether the button that changes the keyboard stands here too, for the pages without that key.
	var hasGlobe = false
	var onTip: ((Tip) -> Void)?
	var onButton: ((KeyKind) -> Void)?
	private let scroll = UIScrollView()
	private let stack = UIStackView()
	/// Beside the offers, so that they never hide the way to the emojis.
	private let always = UIStackView()
	private var shown: [Tip]?
	var look: Look {
		didSet {
			shown = nil
			fillAlways()
		}
	}

	init(look: Look) {
		self.look = look
		super.init(frame: .zero)
		stack.spacing = TipsBar.inset
		stack.distribution = .fillProportionally
		scroll.showsHorizontalScrollIndicator = false
		addSubview(scroll)
		addSubview(always)
		always.translatesAutoresizingMaskIntoConstraints = false
		fillAlways()
		scroll.addSubview(stack)
		scroll.translatesAutoresizingMaskIntoConstraints = false
		stack.translatesAutoresizingMaskIntoConstraints = false
		let content = scroll.contentLayoutGuide
		let frame = scroll.frameLayoutGuide
		NSLayoutConstraint.activate([
			scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: always.leadingAnchor),
			always.trailingAnchor.constraint(equalTo: trailingAnchor), always.bottomAnchor.constraint(equalTo: bottomAnchor),
			always.topAnchor.constraint(equalTo: topAnchor, constant: TipsBar.inset),
			scroll.topAnchor.constraint(equalTo: topAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
			stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: TipsBar.inset),
			stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -TipsBar.inset),
			stack.topAnchor.constraint(equalTo: content.topAnchor, constant: TipsBar.inset),
			stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
			stack.heightAnchor.constraint(equalTo: frame.heightAnchor, constant: -TipsBar.inset),
			stack.widthAnchor.constraint(greaterThanOrEqualTo: frame.widthAnchor, constant: -2 * TipsBar.inset)
		])
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("no storyboard here") }

	func show(_ tips: [Tip]) {
		if tips == shown { return }
		shown = tips
		fill(tips.isEmpty ? withGlobe(TipsBar.buttons) : tips.map(button), besideAlways: !tips.isEmpty)
	}

	func showPageButtons() {
		shown = nil
		fill(withGlobe(TipsBar.pageButtons))
	}

	private func withGlobe(_ kinds: [KeyKind]) -> [UIView] { ((hasGlobe ? [.globe] : []) + kinds).map(button) }

	/// Says something in place of the offers, until the next key.
	func say(_ text: String) {
		shown = nil
		let label = UILabel()
		label.text = text
		label.textColor = UIColor(look.palette.dress(.hide).ink)
		label.font = .systemFont(ofSize: TipsBar.textSize)
		label.adjustsFontSizeToFitWidth = true
		fill([label])
	}

	private func fillAlways() {
		for view in always.arrangedSubviews { view.removeFromSuperview() }
		let emojis = button(.emoji)
		// As wide as the bar is high: the size Apple asks for a target.
		emojis.widthAnchor.constraint(equalToConstant: TipsBar.height).isActive = true
		always.addArrangedSubview(emojis)
	}

	private func fill(_ views: [UIView], besideAlways: Bool = false) {
		always.arrangedSubviews.first?.isHidden = !besideAlways
		for view in stack.arrangedSubviews { view.removeFromSuperview() }
		for view in views { stack.addArrangedSubview(view) }
		scroll.contentOffset = .zero
	}

	private func button(_ kind: KeyKind) -> UIButton {
		var configuration = UIButton.Configuration.plain()
		if let name = KeySign.symbol(kind, isActive: false, isLocked: false) {
			configuration.image = UIImage(systemName: name)
		} else {
			configuration.title = KeySign.text(kind, .emojis) ?? KeySign.name(kind)
		}
		configuration.baseForegroundColor = UIColor(look.palette.dress(.hide).ink)
		let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in self?.onButton?(kind) })
		button.accessibilityLabel = KeySign.name(kind)
		button.accessibilityIdentifier = "bar-\(kind.rawValue)"
		return button
	}

	private func button(_ tip: Tip) -> UIButton {
		var text = AttributedString(tip.label)
		text.font = .systemFont(ofSize: TipsBar.textSize)
		var configuration = UIButton.Configuration.filled()
		let isSure = tip.kind == .correction
		let dress = look.palette.dress(isSure ? .enter : .character)
		if case .hotstring(let left) = tip.kind {
			var rest = AttributedString("\(left) ")
			rest.font = .systemFont(ofSize: TipsBar.textSize)
			rest.foregroundColor = UIColor(look.palette.mark)
			text = rest + text
		} else if isSure {
			text = AttributedString("␣ ", attributes: .init([.font: UIFont.systemFont(ofSize: TipsBar.textSize)])) + text
		}
		configuration.attributedTitle = text
		configuration.titleLineBreakMode = .byTruncatingTail
		configuration.baseBackgroundColor = UIColor(dress.fill)
		configuration.baseForegroundColor = UIColor(dress.ink)
		configuration.background.cornerRadius = look.corner
		let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in self?.onTip?(tip) })
		button.accessibilityLabel = tip.label
		button.accessibilityIdentifier = "tip"
		return button
	}
}
