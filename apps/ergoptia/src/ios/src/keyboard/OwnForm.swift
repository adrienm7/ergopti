// apps/ergoptia/src/ios/src/keyboard/OwnForm.swift

import KeyboardCore
import UIKit

/// Adds a hotstring over the keys, which write in it: no application opens, and the text of the field stays.
final class OwnForm: PageView {
	/// Tells it from the lists, which the model knows.
	static let tag = 100
	/// Under this height of the screen, the two fields share one row.
	private static let low: CGFloat = 480
	/// What the text to write shows of itself: two lines.
	private static let textHeight: CGFloat = 72

	/// Keeps the hotstring, in the place of those it replaces.
	var onAdd: ((Settings.Own, [Settings.Own]) -> Void)?
	private var draft: OwnDraft
	private let trigger = SearchText()
	private let output = SearchText(isText: true)
	private let name = UIButton(type: .system)
	private let text = UIButton(type: .system)
	private let add = UIButton(type: .system)
	private let verdict = UILabel()
	private let proposals = UIStackView()
	private let isLow = UIScreen.main.bounds.height < OwnForm.low
	/// The field the keys write in.
	private var live: SearchText?

	init(_ draft: OwnDraft, look: Look) {
		self.draft = draft
		super.init(look: look, hint: "", isSearched: false)
		output.set(draft.output)
		for (field, button, id) in [(trigger, name, "own-form-trigger"), (output, text, "own-form-output")] {
			button.contentHorizontalAlignment = .leading
			button.accessibilityIdentifier = id
			button.setContentHuggingPriority(.defaultLow, for: .horizontal)
			button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
			button.addAction(UIAction { [weak self] _ in self?.write(in: field) }, for: .touchUpInside)
			field.onChange = { [weak self] _ in self?.changed() }
		}
		text.contentVerticalAlignment = isLow ? .center : .top
		trigger.onEnter = { [weak self] in
			guard let self else { return }
			write(in: output)
		}
		verdict.font = .systemFont(ofSize: 14)
		verdict.textColor = UIColor(look.palette.inkOnBack)
		verdict.adjustsFontSizeToFitWidth = true
		verdict.setContentHuggingPriority(.defaultLow, for: .horizontal)
		verdict.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
		proposals.spacing = PageView.gap
		add.addAction(UIAction { [weak self] _ in self?.tryToAdd() }, for: .touchUpInside)
		add.accessibilityIdentifier = "own-form-add"
		build()
		changed()
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("no storyboard here") }

	override var searchHeight: CGFloat {
		let rows: CGFloat = isLow ? 2 : 3
		return PageView.gap + rows * (PageView.target + PageView.gap) + (isLow ? 0 : OwnForm.textHeight + PageView.gap)
	}

	/// Lets the keys write where something is still missing: the text first when there is none.
	func begin() { write(in: output.text.isEmpty ? output : trigger) }

	private func write(in field: SearchText) {
		guard live !== field else { return }
		live = field
		changed()
		host?.pageSearches(self, field)
	}

	// ======= Parts =======

	private func build() {
		let star = named(Hotstrings.magic, Texts.Own.star, "own-form-star") { [weak self] in
			guard let self else { return }
			write(in: trigger)
			trigger.insert(Hotstrings.magic)
		}
		let cancel = named("Annuler", Texts.Own.cancel, "own-form-cancel") { [weak self] in
			guard let self else { return }
			host?.pageSearches(self, nil)
		}
		let offered = UIScrollView()
		offered.showsHorizontalScrollIndicator = false
		proposals.translatesAutoresizingMaskIntoConstraints = false
		offered.addSubview(proposals)
		let (content, frame) = (offered.contentLayoutGuide, offered.frameLayoutGuide)
		NSLayoutConstraint.activate([
			proposals.leadingAnchor.constraint(equalTo: content.leadingAnchor), proposals.trailingAnchor.constraint(equalTo: content.trailingAnchor),
			proposals.topAnchor.constraint(equalTo: content.topAnchor), proposals.bottomAnchor.constraint(equalTo: content.bottomAnchor),
			proposals.heightAnchor.constraint(equalTo: frame.heightAnchor)
		])
		let rows = isLow
			? [row([cancel, name, star, text, add]), row([offered, verdict])]
			: [row([cancel, verdict, add]), row([name, star]), row([offered]), text]
		let column = UIStackView(arrangedSubviews: rows)
		column.axis = .vertical
		column.spacing = PageView.gap
		column.isLayoutMarginsRelativeArrangement = true
		column.directionalLayoutMargins = .init(
			top: PageView.gap, leading: PageView.gap, bottom: PageView.gap, trailing: PageView.gap)
		if isLow {
			for (one, other, times) in [(text, name, 2), (verdict, offered, 1)] as [(UIView, UIView, CGFloat)] {
				soft(one.widthAnchor.constraint(equalTo: other.widthAnchor, multiplier: times))
			}
		}
		fillBody(column)
	}

	/// The form first has no size at all, against which its own must not break.
	private func soft(_ constraint: NSLayoutConstraint) {
		constraint.priority = .required - 1
		constraint.isActive = true
	}

	private func row(_ views: [UIView]) -> UIStackView {
		let row = UIStackView(arrangedSubviews: views)
		row.spacing = PageView.gap
		soft(row.heightAnchor.constraint(equalToConstant: PageView.target))
		return row
	}

	/// A button that shows its name.
	private func named(_ title: String, _ said: String, _ id: String, _ act: @escaping () -> Void) -> UIButton {
		let button = UIButton(type: .system, primaryAction: UIAction { _ in act() })
		show(title, said, on: button)
		button.accessibilityIdentifier = id
		return button
	}

	private func show(_ title: String, _ said: String, on button: UIButton) {
		let dress = look.palette.dress(.shift)
		var configuration = UIButton.Configuration.filled()
		configuration.title = title
		configuration.titleLineBreakMode = .byTruncatingTail
		configuration.baseBackgroundColor = UIColor(dress.fill)
		configuration.baseForegroundColor = UIColor(dress.ink)
		configuration.background.cornerRadius = look.corner
		configuration.contentInsets = .init(top: 0, leading: PageView.gap * 2, bottom: 0, trailing: PageView.gap * 2)
		button.configuration = configuration
		button.accessibilityLabel = said
		button.setContentHuggingPriority(.required, for: .horizontal)
		button.setContentCompressionResistancePriority(.required, for: .horizontal)
	}

	// ======= What it says =======

	private func changed() {
		(draft.trigger, draft.output) = (trigger.text, output.text)
		show(trigger, isLow ? Texts.Own.triggerShort : Texts.Own.trigger, on: name)
		show(output, Texts.Own.output, on: text)
		text.titleLabel?.numberOfLines = isLow ? 1 : 3
		say(draft.verdict)
		let isTaken = !draft.replaced.isEmpty
		show(isTaken ? Texts.Own.replaceOne : Texts.Own.addOne, isTaken ? Texts.Own.replaceOne : Texts.Own.add, on: add)
		for view in proposals.arrangedSubviews { view.removeFromSuperview() }
		for proposal in draft.proposals {
			let button = named(proposal, Texts.Own.proposed.with("trigger", proposal), "own-form-proposal") { [weak self] in
				guard let self else { return }
				write(in: trigger)
				trigger.set(proposal)
			}
			proposals.addArrangedSubview(button)
		}
	}

	private func show(_ field: SearchText, _ hint: String, on button: UIButton) {
		let isLive = live === field
		dress(button, isLive || !field.text.isEmpty ? field.shown(isLive: isLive) : hint, isLive: isLive)
		button.accessibilityLabel = hint
		button.accessibilityValue = field.text
	}

	private func say(_ text: String) {
		guard verdict.text ?? "" != text else { return }
		verdict.text = text
		if !text.isEmpty { UIAccessibility.post(notification: .announcement, argument: text) }
	}

	private func tryToAdd() {
		if let entry = draft.entry {
			onAdd?(entry, draft.replaced)
			return
		}
		write(in: trigger.text.allSatisfy(\.isWhitespace) ? trigger : output)
		say(Texts.Own.needsBoth)
	}
}
