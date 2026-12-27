// apps/ergoptia/src/ios/src/keyboard/TipsBar.swift

import KeyboardCore
import UIKit

/// What the keyboard offers above the keys, or its buttons when it has nothing to offer.
final class TipsBar: UIView {
	/// The least Apple asks for a target.
	private static let target: CGFloat = 44
	private static let inset: CGFloat = 6
	private static let textSize: CGFloat = 16
	private static let buttons: [KeyKind] = [.emoji, .clips, .undo, .hide]
	/// Under a page of emojis or of copied texts, the keys are away: what is still needed stands here.
	private static let pageButtons: [KeyKind] = [.page, .emoji, .clips, .space, .back]

	/// Whether the button of the emojis stays beside the offers.
	private let keepsEmojis: Bool
	/// Whether an offer recalls the abbreviation it comes from.
	private let recalls: Bool
	/// Whether the button that changes the keyboard stands here too, for the pages without that key.
	var hasGlobe = false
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
	var look: Look {
		didSet {
			shown = nil
			fillAlways()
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
		fillAlways()
		scroll.addSubview(stack)
		scroll.translatesAutoresizingMaskIntoConstraints = false
		stack.translatesAutoresizingMaskIntoConstraints = false
		let content = scroll.contentLayoutGuide
		let frame = scroll.frameLayoutGuide
		NSLayoutConstraint.activate([
			scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: always.leadingAnchor),
			alwaysWidth, always.trailingAnchor.constraint(equalTo: trailingAnchor), always.bottomAnchor.constraint(equalTo: bottomAnchor),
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
		let buttons = TipsBar.buttons.filter { $0 != .emoji || !keysHaveEmojis }
		fill(tips.isEmpty ? withGlobe(buttons) : tips.map(button), besideAlways: !tips.isEmpty)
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
		if !keepsEmojis { return }
		let emojis = button(.emoji)
		always.addArrangedSubview(emojis)
	}

	private func fill(_ views: [UIView], besideAlways: Bool = false) {
		let showsEmojis = besideAlways && keepsEmojis && !keysHaveEmojis
		always.isHidden = !showsEmojis
		// Without a width of its own, the empty place of the button took a third of the bar.
		alwaysWidth.constant = showsEmojis ? TipsBar.target : 0
		// The buttons share the bar, as on Android; an offer takes the room of its word.
		stack.distribution = besideAlways ? .fillProportionally : .fillEqually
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
