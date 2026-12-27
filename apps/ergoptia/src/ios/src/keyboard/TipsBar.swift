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
	static let lentWidth = hideWidth + inset
	/// The arrow that brings the buttons back over the offers, narrow since the offers need the room.
	private static let arrowWidth: CGFloat = 34
	/// The globe comes last, beside the button that hides.
	private static let buttons: [KeyKind] = [.emoji, .clips, .layouts, .undo]
	/// Under a page of emojis or of copied texts, the keys are away: what is still needed stands here.
	private static let pageButtons: [KeyKind] = [.page, .emoji, .clips, .layouts, .space, .back]

	/// Whether the button of the emojis stays beside the offers.
	private let keepsEmojis: Bool
	/// Whether an offer recalls the abbreviation it comes from.
	private let recalls: Bool
	/// What the button of the layouts says, or nil without that button.
	var layoutName: String? {
		didSet { if layoutName != oldValue { shown = nil } }
	}
	/// Whether the button that changes the keyboard stands here too, for the pages without that key.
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
	/// At the far right, whatever the bar shows.
	private let hide = UIView()
	/// The most width the first offers may take, set once the bar has its own.
	private var caps: [NSLayoutConstraint] = []
	private var cappedWidth: CGFloat = 0
	var look: Look {
		didSet {
			shown = nil
			fillAlways()
			fillHide()
		}
	}

	init(look: Look, keepsEmojis: Bool, recalls: Bool) {
		(self.look, self.keepsEmojis, self.recalls) = (look, keepsEmojis, recalls)
		super.init(frame: .zero)
		stack.spacing = TipsBar.inset
		stack.distribution = .fillProportionally
		scroll.showsHorizontalScrollIndicator = false
		addSubview(scroll)
		addSubview(always)
		always.translatesAutoresizingMaskIntoConstraints = false
		addSubview(arrow)
		arrow.translatesAutoresizingMaskIntoConstraints = false
		addSubview(hide)
		hide.translatesAutoresizingMaskIntoConstraints = false
		fillAlways()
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
			alwaysWidth, always.trailingAnchor.constraint(equalTo: hide.leadingAnchor), always.bottomAnchor.constraint(equalTo: bottomAnchor),
			always.topAnchor.constraint(equalTo: topAnchor, constant: TipsBar.inset),
			hide.widthAnchor.constraint(equalToConstant: TipsBar.hideWidth),
			hide.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -TipsBar.inset),
			hide.topAnchor.constraint(equalTo: topAnchor, constant: TipsBar.inset), hide.bottomAnchor.constraint(equalTo: bottomAnchor),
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
		showsButtons = false
		fillLetters()
	}

	/// What stands beside the keys: the offers, or the buttons when there are none or when they were asked for.
	private func fillLetters() {
		let tips = shown ?? []
		let buttons = TipsBar.buttons.filter { ($0 != .emoji || !keysHaveEmojis) && ($0 != .layouts || layoutName != nil) }
		let hasOffers = !tips.isEmpty && !showsButtons
		fill(hasOffers ? tips.map(button) : withGlobe(buttons), besideAlways: hasOffers, hasArrow: !tips.isEmpty)
	}

	private func fillArrow(_ isShown: Bool) {
		arrowPlace.constant = isShown ? TipsBar.arrowWidth : 0
		arrow.isHidden = !isShown
		for view in arrow.arrangedSubviews { view.removeFromSuperview() }
		if !isShown { return }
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

	private func withGlobe(_ kinds: [KeyKind]) -> [UIView] { (kinds + (hasGlobe ? [.globe] : [])).map { button($0) } }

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
		if !keepsEmojis { return }
		let emojis = button(.emoji)
		always.addArrangedSubview(emojis)
	}

	private func fillHide() {
		for view in hide.subviews { view.removeFromSuperview() }
		let dress = look.palette.dress(.hide)
		let button = button(.hide)
		var configuration = button.configuration!
		configuration.background.backgroundColor = UIColor(dress.fill)
		configuration.background.cornerRadius = look.corner
		button.configuration = configuration
		button.frame = hide.bounds
		button.autoresizingMask = [.flexibleWidth, .flexibleHeight]
		hide.addSubview(button)
	}

	/// A finger just past Enter, or past the last digit, still means that key: it does not hide the keyboard.
	override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
		let edge = isBelow ? point.y : bounds.height - point.y
		let isLent = isBesideKeys && edge < KeyboardView.reach && point.x > bounds.width - TipsBar.lentWidth
		return !isLent && super.point(inside: point, with: event)
	}

	override func layoutSubviews() {
		super.layoutSubviews()
		if scroll.bounds.width != cappedWidth { cap() }
	}

	/// Keeps the first offers in sight: a long one is cut rather than the next ones pushed out.
	private func cap() {
		NSLayoutConstraint.deactivate(caps)
		caps = []
		cappedWidth = scroll.bounds.width
		let offers = stack.arrangedSubviews.prefix(TipWidths.seen)
		guard cappedWidth > 0, shown?.isEmpty == false, !offers.isEmpty else { return }
		let gaps = TipsBar.inset * CGFloat(offers.count - 1) + 2 * TipsBar.inset
		let natural = offers.map { Double($0.intrinsicContentSize.width) }
		guard let most = TipWidths.most(natural, room: Double(cappedWidth - gaps)) else { return }
		caps = offers.map { $0.widthAnchor.constraint(lessThanOrEqualToConstant: CGFloat(most)) }
		// A rounding must not break them against the width of the bar.
		for cap in caps { cap.priority = .required - 1 }
		NSLayoutConstraint.activate(caps)
	}

	private func fill(_ views: [UIView], besideAlways: Bool = false, hasArrow: Bool = false) {
		fillArrow(hasArrow)
		let showsEmojis = besideAlways && keepsEmojis && !keysHaveEmojis
		always.isHidden = !showsEmojis
		// Without a width of its own, the empty place of the button took a third of the bar.
		alwaysWidth.constant = showsEmojis ? TipsBar.target : 0
		// The buttons share the bar, as on Android; an offer takes the room of its word.
		stack.distribution = besideAlways ? .fillProportionally : .fillEqually
		for view in stack.arrangedSubviews { view.removeFromSuperview() }
		for view in views { stack.addArrangedSubview(view) }
		scroll.contentOffset = .zero
		cap()
	}

	/// - Parameter isShort: Whether many buttons share the bar: a name would push the last ones out of sight.
	private func button(_ kind: KeyKind, isShort: Bool = false) -> UIButton {
		var configuration = UIButton.Configuration.plain()
		if isShort { configuration.contentInsets = .zero }
		if kind == .space, isShort {
			configuration.title = "␣"
		} else if kind == .layouts, !isShort, let layoutName {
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

	private func button(_ tip: Tip) -> UIButton {
		func written(_ text: String, _ color: Tone? = nil) -> AttributedString {
			var written = AttributedString(text)
			written.font = .systemFont(ofSize: TipsBar.textSize)
			if let color { written.foregroundColor = UIColor(color) }
			return written
		}
		// Only what a key writes right now shows that key: the star before a hotstring, Space before a correction.
		let palette = look.palette
		var sign = AttributedString()
		if case .hotstring(let left) = tip.kind {
			if recalls {
				sign = written("\(tip.removed)\(left) → ", palette.dim)
			} else if left == Hotstrings.magic {
				sign = written("\(Hotstrings.magic) ", palette.mark)
			}
		} else if tip.kind == .correction {
			sign = written("␣ ", palette.mark)
		}
		var configuration = UIButton.Configuration.filled()
		let dress = palette.dress(.character)
		configuration.attributedTitle = sign + written(tip.label)
		configuration.titleLineBreakMode = .byTruncatingTail
		configuration.baseBackgroundColor = UIColor(dress.fill)
		configuration.baseForegroundColor = UIColor(dress.ink)
		configuration.background.cornerRadius = look.corner
		if let edge = palette.edge(of: dress.fill) {
			configuration.background.strokeColor = UIColor(edge)
			configuration.background.strokeWidth = look.edgeWidth
		}
		let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in self?.onTip?(tip) })
		button.accessibilityLabel = tip.label
		button.accessibilityIdentifier = "tip"
		return button
	}
}
