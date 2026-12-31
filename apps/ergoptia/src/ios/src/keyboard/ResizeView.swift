// apps/ergoptia/src/ios/src/keyboard/ResizeView.swift

import KeyboardCore
import UIKit

/// The handles over the keys: one on each side that can move, which a finger drags, and in the middle the same thing by
/// buttons, for who cannot drag. The keys follow; nothing is kept before « Terminé ».
final class ResizeView: UIView {
	private static let gap = CGFloat(ModeData.Drawn.gap)
	/// How long and how thick a handle is drawn; a finger gets the least Apple asks for.
	private static let bar = (long: CGFloat(ModeData.Drawn.handleLong), thin: CGFloat(ModeData.Drawn.handleThin))
	private static let target = CGFloat(Stand.target)
	private static let widest = CGFloat(ModeData.Drawn.cardMost)

	/// What a finger or a screen reader asks.
	enum Ask {
		case hold
		case drag(Handle, Double)
		case step(Handle, isMore: Bool)
		case reset, cancel, done
	}

	/// One side of the keyboard, which VoiceOver sizes by a swipe up or down.
	private final class Grip: UIView {
		let handle: Handle
		let drawn = UIView()
		var onStep: ((Bool) -> Void)?

		init(_ handle: Handle) {
			self.handle = handle
			super.init(frame: .zero)
			let (long, thin) = (ResizeView.bar.long, ResizeView.bar.thin)
			let size = handle.isFlat ? CGSize(width: long, height: thin) : CGSize(width: thin, height: long)
			bounds.size = CGSize(width: max(size.width, ResizeView.target), height: max(size.height, ResizeView.target))
			drawn.bounds.size = size
			drawn.center = CGPoint(x: bounds.midX, y: bounds.midY)
			drawn.layer.cornerRadius = thin / 2
			drawn.layer.borderWidth = 2
			addSubview(drawn)
			isAccessibilityElement = true
			accessibilityTraits = .adjustable
			accessibilityLabel = handle.name
			accessibilityIdentifier = "handle-\(handle.rawValue)"
		}

		@available(*, unavailable)
		required init?(coder: NSCoder) { fatalError("no storyboard here") }

		override func accessibilityIncrement() { onStep?(true) }
		override func accessibilityDecrement() { onStep?(false) }
	}

	var onAsk: ((Ask) -> Void)?
	private let look: Look
	private let grips: [Grip]
	/// The side the two buttons size: the one touched last.
	private var chosen: Handle
	/// Where the finger came.
	private var start = 0.0
	private let card = UIStackView()
	private lazy var cardWidth = card.widthAnchor.constraint(equalToConstant: ResizeView.widest)
	private lazy var cardX = card.centerXAnchor.constraint(equalTo: leftAnchor)
	/// In the middle of the keys, unless large letters need the room above or below.
	private lazy var cardY = card.centerYAnchor.constraint(equalTo: topAnchor)
	private let value = UILabel()
	private let warning = UILabel()
	private lazy var less = button("minus", id: "resize-less") { [weak self] in self?.step(isMore: false) }
	private lazy var more = button("plus", id: "resize-more") { [weak self] in self?.step(isMore: true) }

	init(look: Look, handles: [Handle]) {
		self.look = look
		grips = handles.map { Grip($0) }
		chosen = handles[0]
		super.init(frame: .zero)
		// A touch here moves a side or does nothing: it never writes.
		isMultipleTouchEnabled = false
		accessibilityViewIsModal = true
		for grip in grips {
			grip.onStep = { [weak self] isMore in
				self?.chosen = grip.handle
				self?.step(isMore: isMore)
			}
			let pull = UILongPressGestureRecognizer(target: self, action: #selector(pulled))
			// The finger holds the side as soon as it is on it, and its first point counts.
			(pull.minimumPressDuration, pull.allowableMovement) = (0, .greatestFiniteMagnitude)
			grip.addGestureRecognizer(pull)
			addSubview(grip)
		}
		makeCard()
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("no storyboard here") }

	override func accessibilityPerformEscape() -> Bool {
		onAsk?(.cancel)
		return true
	}

	/// Follows the keys.
	/// - Parameters:
	///   - keys: Where they stand on this view.
	///   - values: What each handle sizes now, as the settings write it.
	///   - isSmall: Whether the keys are narrower than a finger hits well.
	func show(keys: CGRect, values: [Handle: String], isSmall: Bool) {
		for grip in grips {
			let isChosen = grip.handle == chosen
			let mark = UIColor(look.palette.inkOnBack)
			grip.drawn.backgroundColor = isChosen ? mark : UIColor(look.palette.back)
			grip.drawn.layer.borderColor = mark.cgColor
			grip.accessibilityValue = values[grip.handle]
			let point: CGPoint
			switch grip.handle {
			case .top: point = CGPoint(x: keys.midX, y: keys.minY)
			case .bottom: point = CGPoint(x: keys.midX, y: keys.maxY)
			case .left: point = CGPoint(x: keys.minX, y: keys.midY)
			case .right: point = CGPoint(x: keys.maxX, y: keys.midY)
			}
			grip.center = inside(point, grip.bounds.size)
		}
		value.text = "\(chosen.name) : \(values[chosen] ?? "")"
		less.accessibilityLabel = ModeData.Texts.less.with("name", chosen.name)
		more.accessibilityLabel = ModeData.Texts.more.with("name", chosen.name)
		warning.isHidden = !isSmall
		// The handles at both sides stay in sight.
		cardWidth.constant = min(ResizeView.widest, keys.width - 2 * ResizeView.target)
		(cardX.constant, cardY.constant) = (keys.midX, keys.midY)
	}

	/// The nearest place where a view of this size is whole on the keyboard.
	private func inside(_ point: CGPoint, _ size: CGSize) -> CGPoint {
		CGPoint(
			x: max(size.width / 2, min(bounds.width - size.width / 2, point.x)), y: max(size.height / 2, min(bounds.height - size.height / 2, point.y)))
	}

	private func step(isMore: Bool) { onAsk?(.step(chosen, isMore: isMore)) }

	@objc private func pulled(_ gesture: UILongPressGestureRecognizer) {
		guard let grip = gesture.view as? Grip else { return }
		// The keyboard grows upwards while its top is pulled: its lowest line is what stays in place.
		let point = gesture.location(in: self)
		let now = Double(grip.handle.isFlat ? bounds.height - point.y : point.x)
		switch gesture.state {
		case .began:
			(chosen, start) = (grip.handle, now)
			onAsk?(.hold)
		case .changed: onAsk?(.drag(grip.handle, grip.handle == .left ? start - now : now - start))
		default: break
		}
	}

	// ======= Card =======

	private func makeCard() {
		let palette = look.palette
		card.axis = .vertical
		card.spacing = ResizeView.gap
		card.isLayoutMarginsRelativeArrangement = true
		card.directionalLayoutMargins = .init(top: ResizeView.gap, leading: ResizeView.gap, bottom: ResizeView.gap, trailing: ResizeView.gap)
		card.backgroundColor = UIColor(palette.back)
		card.layer.cornerRadius = look.corner
		card.layer.borderWidth = 1
		card.layer.borderColor = UIColor(palette.inkOnBack).cgColor
		for label in [value, warning] {
			label.textColor = UIColor(palette.inkOnBack)
			label.font = .preferredFont(forTextStyle: .footnote)
			label.maximumContentSizeCategory = .extraExtraLarge
			label.textAlignment = .center
			label.numberOfLines = 2
			label.adjustsFontSizeToFitWidth = true
		}
		value.accessibilityIdentifier = "resize-value"
		warning.text = ModeData.Texts.smallKeys.with("least", Int(Tuning.Keyboard.keyLeast))
		let sizes = UIStackView(arrangedSubviews: [less, value, more])
		let ends = UIStackView(arrangedSubviews: [
			button(ModeData.Texts.reset, .reset, id: "resize-reset"), button(ModeData.Texts.cancel, .cancel, id: "resize-cancel"),
			button(ModeData.Texts.done, .done, id: "resize-done")
		])
		ends.distribution = .fillEqually
		for row in [sizes, ends] { row.spacing = ResizeView.gap }
		for part in [warning, sizes, ends] { card.addArrangedSubview(part) }
		card.translatesAutoresizingMaskIntoConstraints = false
		addSubview(card)
		cardY.priority = .defaultHigh
		NSLayoutConstraint.activate([
			cardWidth, cardX, cardY, card.topAnchor.constraint(greaterThanOrEqualTo: topAnchor),
			card.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor)
		])
	}

	private func button(_ symbol: String, id: String, _ act: @escaping () -> Void) -> UIButton {
		var configuration = UIButton.Configuration.filled()
		configuration.image = UIImage(systemName: symbol)
		let button = finished(configuration, id: id, act)
		button.widthAnchor.constraint(equalToConstant: ResizeView.target).isActive = true
		return button
	}

	private func button(_ name: String, _ ask: Ask, id: String) -> UIButton {
		var configuration = UIButton.Configuration.filled()
		var text = AttributedString(name)
		text.font = .preferredFont(forTextStyle: .footnote)
		configuration.attributedTitle = text
		configuration.titleLineBreakMode = .byTruncatingTail
		configuration.contentInsets = .zero
		let button = finished(configuration, id: id) { [weak self] in self?.onAsk?(ask) }
		button.titleLabel?.adjustsFontSizeToFitWidth = true
		return button
	}

	private func finished(_ configuration: UIButton.Configuration, id: String, _ act: @escaping () -> Void) -> UIButton {
		let dress = look.palette.dress(.shift)
		var configuration = configuration
		configuration.baseBackgroundColor = UIColor(dress.fill)
		configuration.baseForegroundColor = UIColor(dress.ink)
		configuration.background.cornerRadius = look.corner
		let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in act() })
		button.maximumContentSizeCategory = .extraExtraLarge
		button.accessibilityIdentifier = id
		button.heightAnchor.constraint(equalToConstant: ResizeView.target).isActive = true
		return button
	}
}
