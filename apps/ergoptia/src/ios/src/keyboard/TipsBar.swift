// apps/ergoptia/src/ios/src/keyboard/TipsBar.swift

import KeyboardCore
import UIKit

/// What the keyboard offers above the keys, or its buttons when it has nothing to offer.
final class TipsBar: UIView {
	/// The least Apple asks for a target.
	private static let target = CGFloat(BarChoices.button)
	static let inset = CGFloat(Tuning.Bar.inset)
	private static let textSize = CGFloat(Tuning.Bar.textSize)
	/// Hiding the keyboard is asked for blindly, from any page: its button is wider and never moves.
	private static let hideWidth = CGFloat(Tuning.Bar.hideWidth)
	/// The width at the left of the bar, over the button that hides, whose edge belongs to the keys.
	var lentWidth: CGFloat { choices.hasHide ? TipsBar.hideWidth + TipsBar.inset : 0 }
	/// The arrow that brings the buttons back over the offers, narrow since the offers need the room.
	private static let arrowWidth = CGFloat(Tuning.Bar.arrowWidth)
	/// The widest the name of the layout may be beside the offers, as a share of the bar.
	private static let nameShare = CGFloat(Tuning.Bar.nameShare)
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
	/// Whether a word is being written: the bar is then for words alone, unless the user keeps the arrow.
	var isWriting = false {
		didSet { if isWriting != oldValue { shown = nil } }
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
	/// Whether the text is left as it is typed, or nil where nothing would change it.
	var isQuiet: Bool? {
		didSet { if isQuiet != oldValue { shown = nil } }
	}
	var onTip: ((Tip) -> Void)?
	/// What a long press on an offer asks; nothing when it does nothing.
	var answers: ((Tip) -> [Typist.Answer])?
	/// An offer was held, and the user answered.
	var onAnswer: ((Typist.Answer, Tip) -> Void)?
	var onButton: ((KeyKind) -> Void)?
	/// The button of a panel was held: the one to begin with from now on, or nil when the user leaves it as it was.
	var onStart: ((Opens?) -> Void)?
	private let scroll = UIScrollView()
	private let stack = UIStackView()
	/// Beside the offers, so that they never hide the way to the emojis.
	private let always = UIStackView()
	private lazy var alwaysWidth = always.widthAnchor.constraint(equalToConstant: 0)
	private var shown: [Tip]?
	/// Beside the button that hides while there are offers: it shows the buttons in their place, then the offers again.
	private let arrow = UIStackView()
	private lazy var arrowPlace = arrow.widthAnchor.constraint(equalToConstant: 0)
	/// Whether the buttons were asked for over these offers.
	private var showsButtons = false
	/// The words per minute, at the end of the bar as on Android, in a place of its own: the offers never move when it changes.
	private let speed = UILabel()
	private static let speedWidth = CGFloat(Tuning.Bar.speedWidth)
	/// The speed of the moment; nil while the user does not want it.
	var wordsPerMinute: Int? {
		didSet {
			if wordsPerMinute == oldValue { return }
			speed.text = wordsPerMinute.map(String.init)
			speed.accessibilityLabel = wordsPerMinute.map { Texts.Keyboard.perMinute.with("count", $0) }
			speedPlace.constant = wordsPerMinute == nil ? 0 : TipsBar.speedWidth
		}
	}
	private lazy var speedPlace = speed.widthAnchor.constraint(equalToConstant: 0)
	/// At the far left, whatever the bar shows; the name of the layout ends the bar, as on Android.
	private let hide = UIView()
	/// The width of each offer, set once the bar has its own.
	private var widths: [NSLayoutConstraint] = []
	private var fitted = CGSize.zero
	/// The width the bar had when its buttons were chosen.
	private var filled: CGFloat = 0
	/// Where the offers begin, and what stretches the buttons over the whole bar.
	private lazy var stackStart = stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: TipsBar.inset)
	/// What stands over the offers, or over the buttons.
	private lazy var stackTop = stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: TipsBar.inset)
	private lazy var stackHeight = stack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor, constant: -TipsBar.inset)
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
		NSLayoutConstraint.activate([
			arrow.leadingAnchor.constraint(equalTo: hide.trailingAnchor), arrowPlace, arrow.bottomAnchor.constraint(equalTo: bottomAnchor),
			arrow.topAnchor.constraint(equalTo: topAnchor, constant: TipsBar.inset),
			scroll.leadingAnchor.constraint(equalTo: arrow.trailingAnchor), scroll.trailingAnchor.constraint(equalTo: always.leadingAnchor),
			alwaysWidth, always.trailingAnchor.constraint(equalTo: speed.leadingAnchor), always.bottomAnchor.constraint(equalTo: bottomAnchor),
			always.topAnchor.constraint(equalTo: topAnchor, constant: TipsBar.inset),
			speedPlace, speed.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -TipsBar.inset),
			speed.topAnchor.constraint(equalTo: topAnchor, constant: TipsBar.inset), speed.bottomAnchor.constraint(equalTo: bottomAnchor),
			hide.widthAnchor.constraint(equalToConstant: choices.hasHide ? TipsBar.hideWidth : 0),
			hide.leadingAnchor.constraint(equalTo: leadingAnchor, constant: TipsBar.inset),
			hide.topAnchor.constraint(equalTo: topAnchor, constant: TipsBar.inset), hide.bottomAnchor.constraint(equalTo: bottomAnchor),
			scroll.topAnchor.constraint(equalTo: topAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
			stackStart, stackFill,
			stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -TipsBar.inset),
			stackTop, stack.bottomAnchor.constraint(equalTo: content.bottomAnchor), stackHeight
		])
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("no storyboard here") }

	func show(_ all: [Tip]) {
		let tips = Tip.ordered(all)
		if tips == shown { return }
		announce(Tip.announced(in: tips, after: shown ?? []))
		shown = tips
		showsButtons = false
		fillLetters()
	}

	/// Tells VoiceOver of a hotstring, once it has said the letter just typed.
	private func announce(_ tip: Tip?) {
		guard let tip, UIAccessibility.isVoiceOverRunning else { return }
		let text = NSAttributedString(string: tip.spoken(star: KeySign.name(.star)), attributes: [.accessibilitySpeechQueueAnnouncement: true])
		UIAccessibility.post(notification: .announcement, argument: text)
	}

	/// What stands beside the keys: the offers, or the buttons when there are none or when they were asked for.
	private func fillLetters() {
		let tips = shown ?? []
		let hasOffers = !tips.isEmpty && !showsButtons
		if hasOffers {
			let hasArrow = !choices.stays && (choices.keepsArrow || !isWriting)
			return fill(tips.filter { !$0.isSmall }.map(offer), small: tips.filter(\.isSmall).map(offer), isOffered: true, hasArrow: hasArrow)
		}
		let buttons = choices.buttons(isWide: isWide, hasEmojis: keysHaveEmojis, needsGlobe: hasGlobe)
		fill(buttons.map { button($0) }, hasArrow: !tips.isEmpty)
	}

	/// The arrow beside the button that hides, while there are offers.
	private func fillStart(hasArrow: Bool) {
		arrow.isHidden = !hasArrow
		for view in arrow.arrangedSubviews { view.removeFromSuperview() }
		arrowPlace.constant = hasArrow ? TipsBar.arrowWidth : 0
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

	/// The offers in sight, for a light that goes over what one sees.
	var inSight: [Tip] {
		layoutIfNeeded()
		return offers.filter { $0.tip.isSmall || $0.frame.minX < scroll.bounds.maxX }.map(\.tip)
	}

	/// Those that slide, then the small ones, which stay at the end of the bar.
	private var offers: [OfferView] { (stack.arrangedSubviews + always.arrangedSubviews).compactMap { $0 as? OfferView } }

	/// Rings the offers the light is on.
	func light(_ isLit: (Int) -> Bool) {
		for (place, offer) in offers.enumerated() { offer.isLit = isLit(place) }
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

	private static func name(_ answer: Typist.Answer) -> String {
		switch answer {
		case .learn: "Apprendre"
		case .forget: "Oublier"
		case .keep: "Garder"
		}
	}

	/// Asks whether to learn or to forget an offer, in its place, until the next key.
	private func ask(_ tip: Tip, _ answers: [Typist.Answer]) {
		shown = nil
		func button(_ answer: Typist.Answer) -> UIButton {
			let name = TipsBar.name(answer)
			let (text, id) = switch answer {
			case .learn(let word): ("\(name) « \(word) »", "tip-learn")
			case .forget(let word): ("\(name) « \(word) »", "tip-forget")
			case .keep: (name, "tip-keep")
			}
			var configuration = UIButton.Configuration.plain()
			configuration.title = text
			configuration.titleLineBreakMode = .byTruncatingMiddle
			configuration.baseForegroundColor = UIColor(look.palette.dress(.hide).ink)
			let button = UIButton(
				configuration: configuration,
				primaryAction: UIAction { [weak self] _ in self?.onAnswer?(answer, tip) })
			button.accessibilityIdentifier = id
			return button
		}
		fill(answers.map(button))
	}

	/// The right end beside the offers: the way to the emojis, the buttons that stay, and the name of the layout last.
	private func fillAlways(_ kinds: [KeyKind], small: [UIView]) {
		always.isHidden = kinds.isEmpty && small.isEmpty
		always.distribution = .fill
		for view in always.arrangedSubviews { view.removeFromSuperview() }
		var width: CGFloat = 0
		for view in small {
			view.widthAnchor.constraint(equalToConstant: TipsBar.target).isActive = true
			width += TipsBar.target
			always.addArrangedSubview(view)
		}
		for kind in kinds {
			let isName = kind == .layouts
			let button = button(kind, isShort: !isName)
			let side = isName
				? min(button.intrinsicContentSize.width + 2 * TipsBar.inset, bounds.width * TipsBar.nameShare) : TipsBar.target
			button.widthAnchor.constraint(equalToConstant: side).isActive = true
			width += side
			always.addArrangedSubview(button)
		}
		// Without a width of its own, the empty place of the button took a third of the bar.
		alwaysWidth.constant = width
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
		let isLent = isBesideKeys && edge < KeyboardView.reach && point.x < lentWidth
		return !isLent && super.point(inside: point, with: event)
	}

	override func layoutSubviews() {
		super.layoutSubviews()
		// Which buttons have room is only known once the bar has its width.
		if shown != nil, bounds.width != filled { fillLetters() }
		if scroll.bounds.size != fitted { fitOffers() }
	}

	/// Keeps the first offers in sight: the last ones leave their room before the first one is cut.
	private func fitOffers() {
		NSLayoutConstraint.deactivate(widths)
		widths = []
		fitted = scroll.bounds.size
		let offers = offers.filter { !$0.tip.isSmall }
		stackFill.isActive = offers.isEmpty
		stackStart.constant = TipsBar.inset
		let height = fitted.height - CGFloat(choices.over)
		guard fitted.width > 0, height > 0, !offers.isEmpty else { return }
		let place = Double(fitted.width - 2 * TipsBar.inset)
		let whole = Set(offers.indices.filter { offers[$0].tip.isWhole })
		let sizes = TipWidths.all(
			offers.map { Double($0.width(height)) }, whole: whole, width: place, gap: choices.gap, fills: choices.fills)
		if choices.centers, sizes.count == 1 {
			let from = Double(scroll.frame.minX + TipsBar.inset)
			stackStart.constant += CGFloat(TipWidths.start(of: sizes[0], from: from, place: place, bar: Double(bounds.width)))
		}
		widths = zip(offers, sizes).map { $0.widthAnchor.constraint(equalToConstant: CGFloat($1)) }
		// A rounding must not break them against the width of the bar.
		for width in widths { width.priority = .required - 1 }
		NSLayoutConstraint.activate(widths)
	}

	private func fill(_ views: [UIView], small: [UIView] = [], isOffered: Bool = false, hasArrow: Bool = false) {
		fillStart(hasArrow: hasArrow)
		filled = bounds.width
		let emojis: [KeyKind] = isOffered && choices.keepsEmojis && !keysHaveEmojis ? [.emoji] : []
		let ends = isOffered && choices.stays ? choices.ends(needsGlobe: hasGlobe) + (choices.hasName ? [.layouts] : []) : []
		let others = (isOffered ? emojis.count + ends.count + small.count : views.count) + (hasArrow ? 1 : 0)
		let hasQuiet = isQuiet.map { isOn in
			choices.showsQuiet(isOn: isOn, beside: others, isOffered: isOffered, in: Double(bounds.width - lentWidth - speedPlace.constant))
		}
		fillAlways(emojis + (hasQuiet == true ? [.quiet] : []) + ends, small: small)
		// The buttons share the bar, as on Android; an offer takes the room of its word.
		stack.distribution = isOffered ? .fill : .fillEqually
		stack.spacing = isOffered ? CGFloat(choices.gap) : TipsBar.inset
		let over = isOffered ? CGFloat(choices.over) : TipsBar.inset
		(stackTop.constant, stackHeight.constant) = (over, -over)
		for view in stack.arrangedSubviews { view.removeFromSuperview() }
		for view in views { stack.addArrangedSubview(view) }
		scroll.contentOffset = .zero
		fitOffers()
	}

	/// - Parameter isShort: Whether many buttons share the bar: a name would push the last ones out of sight.
	private func button(_ kind: KeyKind, isShort: Bool = false) -> UIButton {
		var configuration = UIButton.Configuration.plain()
		let isOn = kind == .quiet && isQuiet == true
		if isShort { configuration.contentInsets = .zero }
		if kind == .space, isShort {
			configuration.title = KeySign.space
		} else if kind == .layouts, !isShort {
			configuration.title = layoutName
			configuration.titleLineBreakMode = .byTruncatingTail
			configuration.contentInsets = .zero
		} else if let name = KeySign.symbol(kind, isActive: isOn, isLocked: false) {
			configuration.image = UIImage(systemName: name)
		} else {
			configuration.title = KeySign.text(kind, .emojis) ?? KeySign.name(kind)
		}
		let dress = look.palette.dress(.hide, isActive: isOn)
		configuration.baseForegroundColor = UIColor(dress.ink)
		if isOn {
			// Text that nothing corrects any more must not go unnoticed.
			configuration.background.backgroundColor = UIColor(dress.fill)
			configuration.background.cornerRadius = look.corner
		}
		let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in self?.onButton?(kind) })
		button.accessibilityLabel = KeySign.name(kind)
		if kind == .layouts { button.accessibilityValue = layoutName }
		if kind == .quiet { button.accessibilityValue = isOn ? "Activé" : "Désactivé" }
		button.accessibilityIdentifier = "bar-\(kind.rawValue)"
		if let panel = Opens(kind) { button.addGestureRecognizer(PanelHold { [weak self] in self?.ask(toStartWith: panel) }) }
		return button
	}

	/// The button of a panel was held: it opens nothing, and says so once.
	private final class PanelHold: UILongPressGestureRecognizer {
		private let action: () -> Void

		init(_ action: @escaping () -> Void) {
			self.action = action
			super.init(target: nil, action: nil)
			addTarget(self, action: #selector(held))
		}

		@objc private func held() { if state == .began { action() } }
	}

	/// Asks whether the keyboard always begins with this panel, in the place of the offers, until the next key.
	private func ask(toStartWith panel: Opens) {
		shown = nil
		func button(_ title: String?, _ symbol: String?, _ name: String, _ id: String, _ chosen: Opens?) -> UIButton {
			var configuration = UIButton.Configuration.plain()
			(configuration.title, configuration.image) = (title, symbol.flatMap { UIImage(systemName: $0) })
			configuration.baseForegroundColor = UIColor(look.palette.dress(.hide).ink)
			let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in self?.onStart?(chosen) })
			(button.accessibilityLabel, button.accessibilityIdentifier) = (name, id)
			return button
		}
		fill([
			button(Texts.Opening.always, nil, Texts.Opening.always, "start-always", panel),
			button(nil, "xmark", Texts.Opening.no, "start-no", nil)
		])
	}

	private func offer(_ tip: Tip) -> UIView {
		let offer = OfferView(tip: tip, look: look, choices: choices)
		offer.addAction(UIAction { [weak self] _ in self?.onTip?(tip) }, for: .touchUpInside)
		let answers = answers?(tip) ?? []
		if let first = answers.first { offer.hold(TipsBar.name(first)) { [weak self] in self?.ask(tip, answers) } }
		return offer
	}
}
