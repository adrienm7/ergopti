// apps/ergoptia/src/ios/src/keyboard/HandStrip.swift

import KeyboardCore
import UIKit

/// What stands beside a keyboard narrower than the screen: buttons that put it elsewhere, and one that gives it the whole
/// width again. The strip takes its own touches, so that none of them falls on the nearest key.
final class HandStrip: UIView {
	private static let target = CGFloat(Stand.target)
	private static let gap: CGFloat = 8

	/// The keyboard takes another mode.
	var onMode: ((KeyboardMode) -> Void)?
	/// A small keyboard goes to another of its places.
	var onPlace: ((Int) -> Void)?
	private(set) var stand: Stand?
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
	func show(_ stand: Stand, _ palette: Palette) {
		self.stand = stand
		isHidden = stand.mode.isAcross
		for view in stack.arrangedSubviews { view.removeFromSuperview() }
		let (toLeft, toRight) = (("chevron.left", ModeData.Texts.toLeft), ("chevron.right", ModeData.Texts.toRight))
		switch stand.mode {
		case .standard, .thumbs: return
		case .left: add(toRight, "stand-other", palette) { [weak self] in self?.onMode?(.right) }
		case .right: add(toLeft, "stand-other", palette) { [weak self] in self?.onMode?(.left) }
		case .float:
			let ways = [toLeft, ("arrow.right.and.line.vertical.and.arrow.left", ModeData.Texts.toCenter), toRight]
			for (place, way) in zip(Stand.places, ways) where place != stand.floatX {
				add(way, "stand-\(place)", palette) { [weak self] in self?.onPlace?(place) }
			}
		}
		add(("arrow.left.and.right", ModeData.Texts.standard), "stand-full", palette) { [weak self] in self?.onMode?(.standard) }
	}

	private func add(_ way: (symbol: String, name: String), _ id: String, _ palette: Palette, _ act: @escaping () -> Void) {
		var configuration = UIButton.Configuration.plain()
		configuration.image = UIImage(systemName: way.symbol)
		configuration.baseForegroundColor = UIColor(palette.inkOnBack)
		configuration.contentInsets = .zero
		let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in act() })
		button.accessibilityLabel = way.name
		button.accessibilityIdentifier = id
		NSLayoutConstraint.activate([
			button.widthAnchor.constraint(equalToConstant: HandStrip.target), button.heightAnchor.constraint(equalToConstant: HandStrip.target)
		])
		stack.addArrangedSubview(button)
	}
}
