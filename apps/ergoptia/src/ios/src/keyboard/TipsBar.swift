// apps/ergoptia/src/ios/src/keyboard/TipsBar.swift

import KeyboardCore
import UIKit

/// What the keyboard offers above the keys, or its buttons when it has nothing to offer.
final class TipsBar: UIView {
	/// The least Apple asks for a target.
	private static let target: CGFloat = 44
	static let inset: CGFloat = 6
	private static let textSize: CGFloat = 16
	/// Hiding the keyboard is asked for blindly, from any page: its button is wider and never moves.
	private static let hideWidth: CGFloat = 54
	/// The width at the right of the bar, over the button that hides, whose edge belongs to the keys.
	var lentWidth: CGFloat { choices.hasHide ? TipsBar.hideWidth + TipsBar.inset : 0 }
	/// The arrow that brings the buttons back over the offers, narrow since the offers need the room.
	private static let arrowWidth: CGFloat = 34
	/// The widest the name of the layout may be beside the offers, as a share of the bar.
	private static let nameShare: CGFloat = 0.32
	/// Under a page of emojis or of copied texts, the keys are away: what is still needed stands here.
	private static let pageButtons: [KeyKind] = [.page, .emoji, .clips, .layouts, .space, .back]

	private let choices: BarChoices
	/// What the button of the layouts says.
	var layoutName = "" {
		didSet { if layoutName != oldValue { shown = nil } }
	}
	/// Whether the screen may cut the keyboard in two.
	var isWide = false {
		didSet { if isWide != oldValue { shown = nil } }
	}
	/// Whether the button that changes the keyboard stands here too: iOS then shows none of its own.
	var hasGlobe = false
	/// Whether the keys are above the bar.
	var isBelow = false
	/// Whether letters stand beside the bar, not a page of emojis or of copied texts.
	var isBesideKeys = true
	/// Whether a key under the bar leads to the emojis already: the bar then gives its place to the rest.
	var keysHaveEmojis = false {
		didSet { if keysHaveEmojis != oldValue { shown = nil } }
	}
	var onTip: ((Tip) -> Void)?
	/// An offer was held: the bar asks whether to forget it.
	var onForget: ((Tip) -> Void)?
	/// Whether an offer may be forgotten.
	var canForget: ((Tip) -> Bool)?
	var onButton: ((KeyKind) -> Void)?
	private let scroll = UIScrollView()
	private let stack = UIStackView()
	/// Beside the offers, so that they never hide the way to the emojis.
	private let always = UIStackView()
	private lazy var alwaysWidth = always.widthAnchor.constraint(equalToConstant: 0)
	private var shown: [Tip]?
	/// At the far left while there are offers: it shows the buttons in their place, then the offers again.
	private let arrow = UIStackView()
	private lazy var arrowPlace = arrow.widthAnchor.constraint(equalToConstant: 0)
	/// Whether the buttons were asked for over these offers.
	private var showsButtons = false
	/// The words per minute, beside the button that hides, in a place of its own: the offers never move when it changes.
	private let speed = UILabel()
	private static let speedWidth: CGFloat = 40
	/// The speed of the moment; nil while the user does not want it.
	var wordsPerMinute: Int? {
		didSet {
			if wordsPerMinute == oldValue { return }
			speed.text = wordsPerMinute.map(String.init)
			speed.accessibilityLabel = wordsPerMinute.map { "\($0) mots par minute" }
			speedPlace.constant = wordsPerMinute == nil ? 0 : TipsBar.speedWidth
		}
	}
	private lazy var speedPlace = speed.widthAnchor.constraint(equalToConstant: 0)
	/// At the far right, whatever the bar shows.
	private let hide = UIView()
	/// The width of each offer, set once the bar has its own.
	private var widths: [NSLayoutConstraint] = []
	private var fitted = CGSize.zero
	/// Where the offers begin, and what stretches the buttons over the whole bar.
	private lazy var stackStart = stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: TipsBar.inset)
	private lazy var stackFill = stack.widthAnchor.constraint(
		greaterThanOrEqualTo: scroll.frameLayoutGuide.widthAnchor, constant: -2 * TipsBar.inset)
	var look: Look {
		didSet {
			shown = nil
			fillHide()
			speed.textColor = UIColor(look.palette.dress(.hide).ink)
		}
	}

	init(look: Look, choices: BarChoices) {
		(self.look, self.choices) = (look, choices)
		super.init(frame: .zero)
		stack.spacing = TipsBar.inset
		stack.distribution = .fillProportionally
		scroll.showsHorizontalScrollIndicator = false
		addSubview(scroll)
		addSubview(always)
		always.translatesAutoresizingMaskIntoConstraints = false
		addSubview(arrow)
		arrow.translatesAutoresizingMaskIntoConstraints = false
		addSubview(speed)
		speed.translatesAutoresizingMaskIntoConstraints = false
		speed.textAlignment = .center
		speed.adjustsFontSizeToFitWidth = true
		speed.font = .monospacedDigitSystemFont(ofSize: TipsBar.textSize, weight: .regular)
		speed.textColor = UIColor(look.palette.dress(.hide).ink)
		speed.accessibilityIdentifier = "bar-speed"
		addSubview(hide)
		hide.translatesAutoresizingMaskIntoConstraints = false
		fillHide()
		scroll.addSubview(stack)
		scroll.translatesAutoresizingMaskIntoConstraints = false
		stack.translatesAutoresizingMaskIntoConstraints = false
		let content = scroll.contentLayoutGuide
		let frame = scroll.frameLayoutGuide
		NSLayoutConstraint.activate([
			arrow.leadingAnchor.constraint(equalTo: leadingAnchor), arrowPlace, arrow.bottomAnchor.constraint(equalTo: bottomAnchor),
			arrow.topAnchor.constraint(equalTo: topAnchor, constant: TipsBar.inset),
			scroll.leadingAnchor.constraint(equalTo: arrow.trailingAnchor), scroll.trailingAnchor.constraint(equalTo: always.leadingAnchor),
			alwaysWidth, always.trailingAnchor.constraint(equalTo: speed.leadingAnchor), always.bottomAnchor.constraint(equalTo: bottomAnchor),
			always.topAnchor.constraint(equalTo: topAnchor, constant: TipsBar.inset),
			speedPlace, speed.trailingAnchor.constraint(equalTo: hide.leadingAnchor),
			speed.topAnchor.constraint(equalTo: topAnchor, constant: TipsBar.inset), speed.bottomAnchor.constraint(equalTo: bottomAnchor),
			hide.widthAnchor.constraint(equalToConstant: choices.hasHide ? TipsBar.hideWidth : 0),
			hide.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -TipsBar.inset),
			hide.topAnchor.constraint(equalTo: topAnchor, constant: TipsBar.inset), hide.bottomAnchor.constraint(equalTo: bottomAnchor),
			scroll.topAnchor.constraint(equalTo: topAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
			stackStart, stackFill,
			stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -TipsBar.inset),
			stack.topAnchor.constraint(equalTo: content.topAnchor, constant: TipsBar.inset),
			stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
			stack.heightAnchor.constraint(equalTo: frame.heightAnchor, constant: -TipsBar.inset)
		])
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("no storyboard here") }

	func show(_ tips: [Tip]) {
		if tips == shown { return }
		shown = tips
		showsButtons = false
		fillLetters()
	}

	/// What stands beside the keys: the offers, or the buttons when there are none or when they were asked for.
	private func fillLetters() {
		let tips = shown ?? []
		let hasOffers = !tips.isEmpty && !showsButtons
		if hasOffers { return fill(tips.map(offer), isOffered: true, hasArrow: !choices.stays) }
		let buttons = choices.buttons(isWide: isWide, hasEmojis: keysHaveEmojis, needsGlobe: hasGlobe)
		fill(buttons.map { button($0) }, hasArrow: !tips.isEmpty)
	}

	/// The left end: the arrow, or the name of the layout beside the offers when the buttons stay.
	private func fillStart(hasArrow: Bool, hasName: Bool) {
		arrow.isHidden = !hasArrow && !hasName
		for view in arrow.arrangedSubviews { view.removeFromSuperview() }
		if hasName {
			let name = button(.layouts)
			arrow.addArrangedSubview(name)
			arrowPlace.constant = min(name.intrinsicContentSize.width + 2 * TipsBar.inset, bounds.width * TipsBar.nameShare)
		} else {
			arrowPlace.constant = hasArrow ? TipsBar.arrowWidth : 0
		}
		if !hasArrow { return }
		var configuration = UIButton.Configuration.plain()
		configuration.image = UIImage(systemName: showsButtons ? "chevron.left" : "chevron.right")
		configuration.contentInsets = .zero
		configuration.baseForegroundColor = UIColor(look.palette.dress(.hide).ink)
		let button = UIButton(
			configuration: configuration,
			primaryAction: UIAction { [weak self] _ in
				self?.showsButtons.toggle()
				self?.fillLetters()
			})
		button.accessibilityLabel = showsButtons ? "Revenir aux suggestions" : "Boutons du clavier"
		button.accessibilityIdentifier = "bar-more"
		arrow.addArrangedSubview(button)
	}

	func showPageButtons() {
		shown = nil
		fill((TipsBar.pageButtons + (hasGlobe ? [.globe] : [])).map { button($0, isShort: true) })
	}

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

	/// Asks whether to forget an offer, in its place, until the next key.
	private func ask(_ tip: Tip) {
		shown = nil
		func answer(_ text: String, _ id: String, _ isYes: Bool) -> UIButton {
			var configuration = UIButton.Configuration.plain()
			configuration.title = text
			configuration.titleLineBreakMode = .byTruncatingMiddle
			configuration.baseForegroundColor = UIColor(look.palette.dress(.hide).ink)
			let button = UIButton(
				configuration: configuration,
				primaryAction: UIAction { [weak self] _ in if isYes { self?.onForget?(tip) } else { self?.onKeep?() } })
			button.accessibilityIdentifier = id
			return button
		}
		fill([answer("Oublier « \(tip.label) »", "tip-forget", true), answer("Garder", "tip-keep", false)])
	}

	/// The offer that was held stays.
	var onKeep: (() -> Void)?

	/// The right end beside the offers: the way to the emojis, and the buttons that stay.
	private func fillAlways(_ kinds: [KeyKind]) {
		always.isHidden = kinds.isEmpty
		// Without a width of its own, the empty place of the button took a third of the bar.
		alwaysWidth.constant = TipsBar.target * CGFloat(kinds.count)
		always.distribution = .fillEqually
		for view in always.arrangedSubviews { view.removeFromSuperview() }
		for kind in kinds { always.addArrangedSubview(button(kind, isShort: true)) }
	}

	private func fillHide() {
		for view in hide.subviews { view.removeFromSuperview() }
		if !choices.hasHide { return }
		let dress = look.palette.dress(.hide)
		let button = button(.hide)
		var configuration = button.configuration!
		configuration.background.backgroundColor = look.seen(dress.fill)
		configuration.background.cornerRadius = look.corner
		button.configuration = configuration
		button.frame = hide.bounds
		button.autoresizingMask = [.flexibleWidth, .flexibleHeight]
		hide.addSubview(button)
	}

	/// A finger just past Enter, or past the last digit, still means that key: it does not hide the keyboard.
	override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
		let edge = isBelow ? point.y : bounds.height - point.y
		let isLent = isBesideKeys && edge < KeyboardView.reach && point.x > bounds.width - lentWidth
		return !isLent && super.point(inside: point, with: event)
	}

	override func layoutSubviews() {
		super.layoutSubviews()
		if scroll.bounds.size != fitted { fitOffers() }
	}

	/// Keeps the first offers in sight: a long one is cut rather than the next ones pushed out.
	private func fitOffers() {
		NSLayoutConstraint.deactivate(widths)
		widths = []
		fitted = scroll.bounds.size
		let offers = stack.arrangedSubviews.compactMap { $0 as? OfferView }
		stackFill.isActive = offers.isEmpty
		stackStart.constant = TipsBar.inset
		let height = fitted.height - TipsBar.inset
		guard fitted.width > 0, height > 0, !offers.isEmpty else { return }
		let place = Double(fitted.width - 2 * TipsBar.inset)
		let sizes = TipWidths.all(offers.map { Double($0.width(height)) }, width: place, gap: Double(TipsBar.inset), fills: choices.fills)
		if choices.centers, sizes.count == 1 {
			let from = Double(scroll.frame.minX + TipsBar.inset)
			stackStart.constant += CGFloat(TipWidths.start(of: sizes[0], from: from, place: place, bar: Double(bounds.width)))
		}
		widths = zip(offers, sizes).map { $0.widthAnchor.constraint(equalToConstant: CGFloat($1)) }
		// A rounding must not break them against the width of the bar.
		for width in widths { width.priority = .required - 1 }
		NSLayoutConstraint.activate(widths)
	}

	private func fill(_ views: [UIView], isOffered: Bool = false, hasArrow: Bool = false) {
		fillStart(hasArrow: hasArrow, hasName: isOffered && choices.stays && choices.hasName)
		let emojis: [KeyKind] = isOffered && choices.keepsEmojis && !keysHaveEmojis ? [.emoji] : []
		fillAlways(emojis + (isOffered && choices.stays ? choices.ends(needsGlobe: hasGlobe) : []))
		// The buttons share the bar, as on Android; an offer takes the room of its word.
		stack.distribution = isOffered ? .fill : .fillEqually
		for view in stack.arrangedSubviews { view.removeFromSuperview() }
		for view in views { stack.addArrangedSubview(view) }
		scroll.contentOffset = .zero
		fitOffers()
	}

	/// - Parameter isShort: Whether many buttons share the bar: a name would push the last ones out of sight.
	private func button(_ kind: KeyKind, isShort: Bool = false) -> UIButton {
		var configuration = UIButton.Configuration.plain()
		if isShort { configuration.contentInsets = .zero }
		if kind == .space, isShort {
			configuration.title = "␣"
		} else if kind == .layouts, !isShort {
			configuration.title = layoutName
			configuration.titleLineBreakMode = .byTruncatingTail
			configuration.contentInsets = .zero
		} else if let name = KeySign.symbol(kind, isActive: false, isLocked: false) {
			configuration.image = UIImage(systemName: name)
		} else {
			configuration.title = KeySign.text(kind, .emojis) ?? KeySign.name(kind)
		}
		configuration.baseForegroundColor = UIColor(look.palette.dress(.hide).ink)
		let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in self?.onButton?(kind) })
		button.accessibilityLabel = KeySign.name(kind)
		if kind == .layouts { button.accessibilityValue = layoutName }
		button.accessibilityIdentifier = "bar-\(kind.rawValue)"
		return button
	}

	private func offer(_ tip: Tip) -> UIView {
		let offer = OfferView(tip: tip, look: look, choices: choices)
		offer.addAction(UIAction { [weak self] _ in self?.onTip?(tip) }, for: .touchUpInside)
		if canForget?(tip) == true { offer.onHold = { [weak self] in self?.ask(tip) } }
		return offer
	}
}
