// apps/ergoptia/src/ios/src/keyboard/HandStrip.swift

import KeyboardCore
import UIKit

/// What stands beside a keyboard for one hand: a button that puts it at the other side, one that gives it the whole width.
/// The strip takes its own touches, so that none of them falls on the nearest key.
final class HandStrip: UIView {
	/// The least Apple asks for a target.
	private static let target: CGFloat = 44
	private static let gap: CGFloat = 8

	var onStand: ((Stand.Side) -> Void)?
	private(set) var side = Stand.Side.full
	private let stack = UIStackView()

	override init(frame: CGRect) {
		super.init(frame: frame)
		stack.axis = .vertical
		stack.spacing = HandStrip.gap
		stack.translatesAutoresizingMaskIntoConstraints = false
		addSubview(stack)
		NSLayoutConstraint.activate([
			stack.centerXAnchor.constraint(equalTo: centerXAnchor), stack.centerYAnchor.constraint(equalTo: centerYAnchor)
		])
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("no storyboard here") }

	/// Shows the buttons for a keyboard that stands there; none when it takes the whole width.
	func show(_ stand: Stand.Side, _ palette: Palette) {
		side = stand
		isHidden = stand == .full
		for view in stack.arrangedSubviews { view.removeFromSuperview() }
		if stand == .full { return }
		let isLeft = stand == .left
		stack.addArrangedSubview(
			button(
				isLeft ? "chevron.right" : "chevron.left", isLeft ? "Passer le clavier à droite" : "Passer le clavier à gauche", "stand-other",
				isLeft ? .right : .left, palette))
		stack.addArrangedSubview(
			button("arrow.left.and.right", "Clavier sur toute la largeur", "stand-full", .full, palette))
	}

	private func button(_ symbol: String, _ name: String, _ id: String, _ stand: Stand.Side, _ palette: Palette) -> UIButton {
		var configuration = UIButton.Configuration.plain()
		configuration.image = UIImage(systemName: symbol)
		configuration.baseForegroundColor = UIColor(palette.inkOnBack)
		let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in self?.onStand?(stand) })
		button.accessibilityLabel = name
		button.accessibilityIdentifier = id
		NSLayoutConstraint.activate([
			button.widthAnchor.constraint(equalToConstant: HandStrip.target), button.heightAnchor.constraint(equalToConstant: HandStrip.target)
		])
		return button
	}
}
