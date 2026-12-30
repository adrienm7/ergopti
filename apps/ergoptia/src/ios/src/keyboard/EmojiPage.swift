// apps/ergoptia/src/ios/src/keyboard/EmojiPage.swift

import KeyboardCore
import UIKit

/// The page of emojis: the most used ones, then those of Unicode by group, a search and the skin tones.
final class EmojiPage: PageView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
	private static let side: CGFloat = 44
	private static let textSize: CGFloat = 30
	private static let mostRows = 3
	/// The sign of each group, in the order of Unicode, after that of the most used ones.
	private static let symbols = [
		"clock", "face.smiling", "person", "leaf", "cup.and.saucer", "car", "soccerball", "lightbulb", "heart", "flag"
	]

	private final class Cell: UICollectionViewCell {
		static let id = "emoji"
		let label = UILabel()
		/// A small corner tells that a long press gives the skin tones.
		private let corner = CAShapeLayer()

		override init(frame: CGRect) {
			super.init(frame: frame)
			label.frame = contentView.bounds
			label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
			label.font = .systemFont(ofSize: EmojiPage.textSize)
			label.textAlignment = .center
			contentView.addSubview(label)
			let (end, size) = (EmojiPage.side - 3, CGFloat(5))
			let path = UIBezierPath()
			path.move(to: CGPoint(x: end, y: end - size))
			path.addLine(to: CGPoint(x: end, y: end))
			path.addLine(to: CGPoint(x: end - size, y: end))
			path.close()
			corner.path = path.cgPath
			contentView.layer.addSublayer(corner)
			isAccessibilityElement = true
			accessibilityTraits = .keyboardKey
		}

		@available(*, unavailable)
		required init?(coder: NSCoder) { fatalError("no storyboard here") }

		func show(_ text: String, _ name: String, hasTones: Bool, _ ink: Tone) {
			label.text = text
			corner.isHidden = !hasTones
			corner.fillColor = UIColor(ink).cgColor
			accessibilityLabel = name
			accessibilityHint = hasTones ? "Appui long : couleurs de peau" : nil
		}
	}

	/// Writes an emoji, counted without its skin tone.
	var onEmoji: ((_ emoji: Emojis.Emoji, _ written: String) -> Void)?
	/// The skin tone of an emoji was chosen.
	var onTone: ((_ emoji: Emojis.Emoji, _ written: String) -> Void)?
	private let emojis: Emojis
	private let texts: Emojis.Texts
	private let uses: [String: Double]
	private var tones: [String: String]
	private let waits: String
	private var sections: [(title: String, emojis: [Emojis.Emoji])] = []
	private let grid: UICollectionView
	private let tabs = UIStackView()
	private var current = 0
	private var toneRow: UIView?

	/// - Parameters:
	///   - tones: The skin tone last chosen for each emoji.
	///   - waits: What the search says while the names of the emojis are still to come.
	init(emojis: Emojis, texts: Emojis.Texts, uses: [String: Double], tones: [String: String], waits: String, look: Look) {
		(self.emojis, self.texts, self.uses, self.tones, self.waits) = (emojis, texts, uses, tones, waits)
		let layout = UICollectionViewFlowLayout()
		layout.itemSize = CGSize(width: EmojiPage.side, height: EmojiPage.side)
		(layout.minimumInteritemSpacing, layout.minimumLineSpacing) = (0, 0)
		layout.sectionInset = UIEdgeInsets(top: 0, left: PageView.gap, bottom: PageView.gap, right: PageView.gap)
		layout.sectionHeadersPinToVisibleBounds = true
		grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
		tabs.distribution = .fillEqually
		super.init(look: look, hint: "Rechercher un emoji", footer: tabs)
		grid.backgroundColor = .clear
		grid.register(Cell.self, forCellWithReuseIdentifier: Cell.id)
		grid.register(
			PageTitle.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: PageTitle.id)
		grid.dataSource = self
		grid.delegate = self
		grid.accessibilityIdentifier = "emojis"
		grid.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(held)))
		fillBody(grid)
		fill()
		showTabs()
	}

	private var most: [Emojis.Emoji] {
		let columns = max(1, Int((UIScreen.main.bounds.width - 2 * PageView.gap) / EmojiPage.side))
		return emojis.mostUsed(uses, usual: texts.usual, max: EmojiPage.mostRows * columns)
	}

	override func fill() {
		closeTones()
		if search != nil {
			let found = asked.contains { !$0.isWhitespace } ? emojis.search(asked, uses: uses, usual: texts.usual) : most
			sections = [("", found)]
			let none = emojis.hasNames ? "Aucun emoji pour « \(asked) »" : waits
			grid.backgroundView = found.isEmpty ? notice(none) : nil
		} else {
			sections = [("Les plus utilisés", most)] + emojis.groups.map { (texts.titles[$0.name] ?? $0.name, $0.emojis) }
			grid.backgroundView = nil
		}
		grid.reloadData()
		grid.contentOffset = .zero
	}

	/// Writes the first emoji found.
	override func entered() { if let first = sections.first?.emojis.first { write(first) } }

	private func written(_ emoji: Emojis.Emoji) -> String { tones[emoji.id] ?? emoji.id }

	private func write(_ emoji: Emojis.Emoji) { onEmoji?(emoji, written(emoji)) }

	// ======= Groups =======

	private func showTabs() {
		for view in tabs.arrangedSubviews { view.removeFromSuperview() }
		for (i, symbol) in EmojiPage.symbols.prefix(sections.count).enumerated() {
			tabs.addArrangedSubview(
				button(symbol, sections[i].title, id: "emoji-group-\(i)", isChosen: i == current) { [weak self] in self?.show(group: i) })
		}
	}

	private func show(group: Int) {
		guard group < sections.count, !sections[group].emojis.isEmpty else { return }
		grid.layoutIfNeeded()
		let first = IndexPath(item: 0, section: group)
		guard let place = grid.layoutAttributesForItem(at: first) else { return }
		// The title pinned at the top would hide the first row.
		let end = max(0, grid.contentSize.height - grid.bounds.height)
		grid.setContentOffset(CGPoint(x: 0, y: min(end, max(0, place.frame.minY - PageTitle.height))), animated: false)
		select(group)
	}

	private func select(_ group: Int) {
		guard group != current else { return }
		current = group
		showTabs()
	}

	func scrollViewDidScroll(_ scrollView: UIScrollView) {
		guard search == nil, scrollView.isDragging || scrollView.isDecelerating else { return }
		closeTones()
		let middle = CGPoint(x: grid.bounds.midX, y: grid.contentOffset.y + PageTitle.height + 1)
		if let place = grid.indexPathForItem(at: middle) ?? grid.indexPathsForVisibleItems.min() { select(place.section) }
	}

	// ======= Skin tones =======

	@objc private func held(_ gesture: UILongPressGestureRecognizer) {
		guard gesture.state == .began, let place = grid.indexPathForItem(at: gesture.location(in: grid)) else { return }
		showTones(sections[place.section].emojis[place.item])
	}

	/// The tones of an emoji take the bottom of the list, in reach of the thumb: two persons have twenty-five of them.
	private func showTones(_ emoji: Emojis.Emoji) {
		closeTones()
		if emoji.tones.isEmpty { return }
		let row = UIScrollView()
		let stack = UIStackView()
		for written in [emoji.id] + emoji.tones {
			let button = UIButton(
				type: .custom,
				primaryAction: UIAction { [weak self] _ in
					guard let self else { return }
					tones[emoji.id] = written == emoji.id ? nil : written
					onTone?(emoji, written)
					write(emoji)
					closeTones()
					grid.reloadData()
				})
			button.setTitle(written, for: .normal)
			button.titleLabel?.font = .systemFont(ofSize: EmojiPage.textSize)
			button.accessibilityLabel = texts.name(emoji, as: written)
			button.accessibilityIdentifier = "tone"
			button.widthAnchor.constraint(equalToConstant: EmojiPage.side).isActive = true
			stack.addArrangedSubview(button)
		}
		row.backgroundColor = UIColor(look.palette.key)
		row.layer.cornerRadius = look.corner
		let width = CGFloat(emoji.tones.count + 1) * EmojiPage.side
		stack.frame = CGRect(x: 0, y: 0, width: width, height: EmojiPage.side)
		row.contentSize = stack.frame.size
		row.addSubview(stack)
		row.frame = CGRect(
			x: PageView.gap, y: body.bounds.height - EmojiPage.side - PageView.gap,
			width: min(width, body.bounds.width - 2 * PageView.gap), height: EmojiPage.side)
		body.addSubview(row)
		toneRow = row
		UIAccessibility.post(notification: .layoutChanged, argument: stack.arrangedSubviews.first)
	}

	private func closeTones() {
		toneRow?.removeFromSuperview()
		toneRow = nil
	}

	// ======= List =======

	func numberOfSections(in collectionView: UICollectionView) -> Int { sections.count }

	func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { sections[section].emojis.count }

	func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
		let cell = collectionView.dequeueReusableCell(withReuseIdentifier: Cell.id, for: indexPath) as! Cell
		let emoji = sections[indexPath.section].emojis[indexPath.item]
		cell.show(written(emoji), texts.name(emoji, as: written(emoji)), hasTones: !emoji.tones.isEmpty, look.palette.dimOnBack)
		cell.accessibilityCustomActions = emoji.tones.isEmpty
			? nil
			: [UIAccessibilityCustomAction(name: "Couleurs de peau") { [weak self] _ in
				self?.showTones(emoji)
				return true
			}]
		return cell
	}

	func collectionView(
		_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath
	) -> UICollectionReusableView {
		let view = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: PageTitle.id, for: indexPath)
		(view as! PageTitle).show(sections[indexPath.section].title, look.palette)
		return view
	}

	func collectionView(
		_ collectionView: UICollectionView, layout: UICollectionViewLayout, referenceSizeForHeaderInSection section: Int
	) -> CGSize { sections[section].title.isEmpty ? .zero : CGSize(width: collectionView.bounds.width, height: PageTitle.height) }

	func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
		collectionView.deselectItem(at: indexPath, animated: false)
		write(sections[indexPath.section].emojis[indexPath.item])
	}
}
