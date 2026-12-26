// apps/ergoptia/src/ios/src/keyboard/EmojiPage.swift

import KeyboardCore
import UIKit

/// The page of emojis: the most used ones, then those of Unicode by group.
final class EmojiPage: UIView, UICollectionViewDataSource, UICollectionViewDelegate {
	private static let cell = "emoji"
	private static let side: CGFloat = 44
	private static let textSize: CGFloat = 30
	private static let mostUsed = 24

	private final class Cell: UICollectionViewCell {
		let label = UILabel()

		override init(frame: CGRect) {
			super.init(frame: frame)
			label.frame = contentView.bounds
			label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
			label.font = .systemFont(ofSize: EmojiPage.textSize)
			label.textAlignment = .center
			contentView.addSubview(label)
			isAccessibilityElement = true
			accessibilityTraits = .keyboardKey
		}

		@available(*, unavailable)
		required init?(coder: NSCoder) { fatalError("no storyboard here") }
	}

	var onEmoji: ((String) -> Void)?
	private let sections: [[Emojis.Emoji]]
	private let grid: UICollectionView

	init(emojis: Emojis, uses: [String: Double]) {
		let all = emojis.groups.flatMap(\.emojis)
		let byId = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
		let used = Emojis.mostUsed(uses, max: EmojiPage.mostUsed).compactMap { byId[$0] }
		sections = (used.isEmpty ? [] : [used]) + emojis.groups.map(\.emojis)
		let layout = UICollectionViewFlowLayout()
		layout.itemSize = CGSize(width: EmojiPage.side, height: EmojiPage.side)
		(layout.minimumInteritemSpacing, layout.minimumLineSpacing) = (0, 0)
		layout.sectionInset = UIEdgeInsets(top: 0, left: 4, bottom: 8, right: 4)
		grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
		super.init(frame: .zero)
		grid.backgroundColor = .clear
		grid.register(Cell.self, forCellWithReuseIdentifier: EmojiPage.cell)
		grid.dataSource = self
		grid.delegate = self
		grid.frame = bounds
		grid.autoresizingMask = [.flexibleWidth, .flexibleHeight]
		grid.accessibilityIdentifier = "emojis"
		addSubview(grid)
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("no storyboard here") }

	func numberOfSections(in collectionView: UICollectionView) -> Int { sections.count }

	func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
		sections[section].count
	}

	func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
		let cell = collectionView.dequeueReusableCell(withReuseIdentifier: EmojiPage.cell, for: indexPath) as! Cell
		let emoji = sections[indexPath.section][indexPath.item]
		cell.label.text = emoji.id
		cell.accessibilityLabel = emoji.name
		return cell
	}

	func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
		collectionView.deselectItem(at: indexPath, animated: false)
		onEmoji?(sections[indexPath.section][indexPath.item].id)
	}
}
