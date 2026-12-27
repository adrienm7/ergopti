// apps/ergoptia/src/ios/src/keyboard/ClipPage.swift

import KeyboardCore
import UIKit

/// The page of copied texts: a tap writes one. The pinned ones come first, a search finds a text by its words or by what
/// it is, and the button at the end of each opens what else can be done with it.
final class ClipPage: PageView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
	/// How the texts are shown, a setting both phones share.
	private enum Style: String {
		case cards, lines, days
	}

	/// The least width of a card, and the lines it shows.
	private static let cardWidth: CGFloat = 170
	private static let cardLines = 3
	private static let lineHeight: CGFloat = 20
	private static let textSize: CGFloat = 16

	private final class Cell: UICollectionViewCell {
		static let id = "clip"
		private let label = UILabel()
		private let mark = UIImageView()
		private let more = UIButton(type: .system)
		private let acts = UIStackView()
		private var open: (() -> Void)?

		override init(frame: CGRect) {
			super.init(frame: frame)
			label.font = .systemFont(ofSize: ClipPage.textSize)
			more.configuration = .plain()
			more.configuration?.image = UIImage(systemName: "ellipsis")
			more.addAction(UIAction { [weak self] _ in self?.open?() }, for: .touchUpInside)
			mark.contentMode = .center
			mark.setContentHuggingPriority(.required, for: .horizontal)
			mark.setContentCompressionResistancePriority(.required, for: .horizontal)
			let row = UIStackView(arrangedSubviews: [mark, label, more])
			row.spacing = PageView.gap
			row.isLayoutMarginsRelativeArrangement = true
			row.directionalLayoutMargins = .init(top: 0, leading: PageView.gap * 2, bottom: 0, trailing: 0)
			acts.distribution = .fillEqually
			for view in [row, acts] {
				view.frame = contentView.bounds
				view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
				contentView.addSubview(view)
			}
			let width = more.widthAnchor.constraint(equalToConstant: PageView.target)
			width.priority = .required - 1
			width.isActive = true
			isAccessibilityElement = true
			accessibilityTraits = .button
		}

		@available(*, unavailable)
		required init?(coder: NSCoder) { fatalError("no storyboard here") }

		/// - Parameter actions: What replaces the text once its button was pressed, or nil while it was not.
		func show(_ clip: Clips.Clip, _ kind: String?, lines: Int, look: Look, actions: [UIView]?, open: @escaping () -> Void) {
			self.open = open
			let dress = look.palette.dress(.character)
			label.text = clip.text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
			label.numberOfLines = lines
			label.textColor = UIColor(dress.ink)
			more.configuration?.baseForegroundColor = UIColor(dress.ink)
			mark.image = clip.isPinned ? UIImage(systemName: "pin.fill") : nil
			mark.tintColor = UIColor(look.palette.mark)
			mark.isHidden = !clip.isPinned
			contentView.backgroundColor = UIColor(dress.fill)
			contentView.layer.cornerRadius = look.corner
			contentView.layer.borderColor = look.palette.edge(of: dress.fill).map { UIColor($0).cgColor }
			contentView.layer.borderWidth = look.edgeWidth
			for view in acts.arrangedSubviews { view.removeFromSuperview() }
			for view in actions ?? [] { acts.addArrangedSubview(view) }
			acts.isHidden = actions == nil
			acts.superview?.subviews.first?.isHidden = actions != nil
			isAccessibilityElement = actions == nil
			accessibilityLabel = [clip.isPinned ? "Épinglé" : nil, kind, label.text].compactMap { $0 }.joined(separator: ", ")
		}
	}

	var onClip: ((String) -> Void)?
	/// The texts changed: they are kept.
	var onChange: ((Clips) -> Void)?
	private var clips: Clips
	private let style: Style
	private let empty: String
	private var sections: [(title: String, clips: [Clips.Clip])] = []
	/// The text whose actions are shown.
	private var opened: String?
	private let grid: UICollectionView

	/// - Parameter notice: What to say when there is nothing to show, for instance that iOS asks for full access.
	init(clips: Clips, style: String, notice: String, look: Look) {
		(self.clips, empty) = (clips, notice)
		self.style = Style(rawValue: style) ?? .cards
		let layout = UICollectionViewFlowLayout()
		(layout.minimumInteritemSpacing, layout.minimumLineSpacing) = (PageView.gap, PageView.gap)
		layout.sectionInset = UIEdgeInsets(top: 0, left: PageView.gap, bottom: PageView.gap, right: PageView.gap)
		grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
		super.init(look: look, hint: "Rechercher un texte copié")
		grid.backgroundColor = .clear
		grid.register(Cell.self, forCellWithReuseIdentifier: Cell.id)
		grid.register(
			PageTitle.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: PageTitle.id)
		grid.dataSource = self
		grid.delegate = self
		grid.accessibilityIdentifier = "clips"
		fillBody(grid)
		fill()
	}

	override func fill() {
		let found = clips.found(asked)
		let pinned = found.filter(\.isPinned)
		let others = found.filter { !$0.isPinned }
		if style == .days {
			sections = pinned.isEmpty ? [] : [("Épinglés", pinned)]
			for clip in others {
				let day = ClipPage.day(clip.at)
				if sections.last?.title == day { sections[sections.count - 1].clips.append(clip) } else { sections.append((day, [clip])) }
			}
		} else {
			sections = [("", found)]
		}
		grid.backgroundView = found.isEmpty ? notice(asked.isEmpty ? empty : "Aucun texte copié pour « \(asked) »") : nil
		grid.reloadData()
	}

	/// « Aujourd’hui », « Hier », then the date.
	private static func day(_ at: Double) -> String {
		let format = DateFormatter()
		format.locale = Locale(identifier: "fr_FR")
		(format.dateStyle, format.timeStyle, format.doesRelativeDateFormatting) = (.full, .none, true)
		let day = format.string(from: Date(timeIntervalSinceReferenceDate: at))
		return day.prefix(1).uppercased() + day.dropFirst()
	}

	/// Writes the first text found.
	override func entered() { if let first = sections.first?.clips.first { onClip?(first.text) } }

	private func change(_ act: (inout Clips) -> Void) {
		act(&clips)
		opened = nil
		onChange?(clips)
		fill()
	}

	private func actions(_ clip: Clips.Clip) -> [UIView] {
		[
			button(clip.isPinned ? "pin.slash" : "pin", clip.isPinned ? "Ne plus épingler" : "Épingler", id: "clip-pin") { [weak self] in
				self?.change { $0.pin(clip.text, !clip.isPinned) }
			},
			button("trash", "Oublier ce texte", id: "clip-forget") { [weak self] in self?.change { $0.remove(clip.text) } },
			button("xmark", "Revenir au texte", id: "clip-back") { [weak self] in
				self?.opened = nil
				self?.fill()
			}
		]
	}

	// ======= List =======

	func numberOfSections(in collectionView: UICollectionView) -> Int { sections.count }

	func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { sections[section].clips.count }

	func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
		let cell = collectionView.dequeueReusableCell(withReuseIdentifier: Cell.id, for: indexPath) as! Cell
		let clip = sections[indexPath.section].clips[indexPath.item]
		let kind = clips.rules.kind(clip.text)
		cell.show(
			clip, kind == .text ? nil : clips.rules.name(kind), lines: style == .cards ? ClipPage.cardLines : 1, look: look,
			actions: opened == clip.text ? actions(clip) : nil
		) { [weak self] in
			self?.opened = clip.text
			self?.fill()
		}
		cell.accessibilityCustomActions = [
			UIAccessibilityCustomAction(name: clip.isPinned ? "Ne plus épingler" : "Épingler") { [weak self] _ in
				self?.change { $0.pin(clip.text, !clip.isPinned) }
				return true
			},
			UIAccessibilityCustomAction(name: "Oublier ce texte") { [weak self] _ in
				self?.change { $0.remove(clip.text) }
				return true
			}
		]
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

	func collectionView(
		_ collectionView: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath
	) -> CGSize {
		let room = max(PageView.target, collectionView.bounds.width - 2 * PageView.gap)
		let columns = style == .cards ? max(1, floor((room + PageView.gap) / (ClipPage.cardWidth + PageView.gap))) : 1
		let width = floor((room - (columns - 1) * PageView.gap) / columns)
		let isCard = style == .cards
		return CGSize(width: width, height: isCard ? CGFloat(ClipPage.cardLines) * ClipPage.lineHeight + 2 * PageView.gap : PageView.target)
	}

	func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
		collectionView.deselectItem(at: indexPath, animated: false)
		let clip = sections[indexPath.section].clips[indexPath.item]
		if opened != clip.text { onClip?(clip.text) }
	}
}
