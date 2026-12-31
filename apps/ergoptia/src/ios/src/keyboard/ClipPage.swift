// apps/ergoptia/src/ios/src/keyboard/ClipPage.swift

import KeyboardCore
import UIKit

/// The page of copies: a tap writes a text, or puts a picture back for the application to paste. The pinned ones come
/// first, a search finds one by its words or by what it is, and the button at the end of each opens what else can be done
/// with it. Several may be chosen and pasted together.
final class ClipPage: PageView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
	/// The least width of a card, and the lines it shows.
	private static let cardWidth: CGFloat = 170
	private static let cardLines = 3
	private static let lineHeight: CGFloat = 20
	private static let textSize: CGFloat = 16

	private final class Cell: UICollectionViewCell {
		static let id = "clip"
		private let picture = UIImageView()
		private let label = UILabel()
		private let mark = UIImageView()
		private let more = UIButton(type: .system)
		private let row = UIStackView()
		private let acts = UIStackView()
		private var open: (() -> Void)?

		override init(frame: CGRect) {
			super.init(frame: frame)
			label.font = .systemFont(ofSize: ClipPage.textSize)
			more.configuration = .plain()
			more.configuration?.image = UIImage(systemName: "ellipsis")
			more.addAction(UIAction { [weak self] _ in self?.open?() }, for: .touchUpInside)
			picture.contentMode = .scaleAspectFit
			mark.contentMode = .center
			mark.setContentHuggingPriority(.required, for: .horizontal)
			mark.setContentCompressionResistancePriority(.required, for: .horizontal)
			for view in [mark, picture, label, more] { row.addArrangedSubview(view) }
			row.spacing = PageView.gap
			row.isLayoutMarginsRelativeArrangement = true
			row.directionalLayoutMargins = .init(top: 0, leading: PageView.gap * 2, bottom: 0, trailing: 0)
			acts.distribution = .fillEqually
			for view in [row, acts] {
				view.frame = contentView.bounds
				view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
				contentView.addSubview(view)
			}
			for (view, width) in [(more, PageView.target), (picture, PageView.target * 1.5)] as [(UIView, CGFloat)] {
				let width = view.widthAnchor.constraint(equalToConstant: width)
				width.priority = .required - 1
				width.isActive = true
			}
			isAccessibilityElement = true
			accessibilityTraits = .button
		}

		@available(*, unavailable)
		required init?(coder: NSCoder) { fatalError("no storyboard here") }

		/// - Parameter actions: What replaces the card once its button was pressed, or nil while it was not.
		func show(_ face: ClipShelf.Face, image: UIImage?, lines: Int, look: Look, actions: [UIView]?, open: @escaping () -> Void) {
			self.open = open
			let dress = look.palette.dress(face.rank == nil ? .character : .shift, isActive: face.rank != nil)
			label.text = face.text
			label.numberOfLines = lines
			label.textColor = UIColor(dress.ink)
			picture.image = image
			picture.isHidden = image == nil
			more.configuration?.baseForegroundColor = UIColor(dress.ink)
			more.isHidden = !face.hasMore
			let symbol = face.rank.map { "\($0).circle.fill" } ?? face.symbol
			mark.image = symbol.flatMap { UIImage(systemName: $0) }
			mark.tintColor = UIColor(face.rank == nil ? look.palette.mark : dress.ink)
			mark.isHidden = symbol == nil
			contentView.backgroundColor = UIColor(dress.fill)
			contentView.layer.cornerRadius = look.corner
			contentView.layer.borderColor = look.palette.edge(of: dress.fill).map { UIColor($0).cgColor }
			contentView.layer.borderWidth = look.edgeWidth
			for view in acts.arrangedSubviews { view.removeFromSuperview() }
			for view in actions ?? [] { acts.addArrangedSubview(view) }
			acts.isHidden = actions == nil
			row.isHidden = actions != nil
			isAccessibilityElement = actions == nil
			accessibilityTraits = face.rank == nil ? .button : [.button, .selected]
			accessibilityLabel = face.spoken
		}
	}

	var onText: ((String) -> Void)?
	var onPicture: ((Clips.Picture) -> Void)?
	/// The copies changed: they are kept.
	var onChange: ((Clips) -> Void)?
	/// What stands between the copies pasted together was chosen.
	var onJoin: ((String) -> Void)?
	private var shelf: ClipShelf { didSet { showChoice() } }
	private let empty: String
	private var sections: [ClipShelf.Section] = []
	private let grid: UICollectionView
	private let choose = UIButton(type: .system)
	private let sort = UIButton(type: .system)
	private let bin = UIButton(type: .system)
	private let together = UIStackView()
	/// The pinned copies while the user puts them in order.
	private var order: ClipOrder?

	/// - Parameter notice: What to say when there is nothing to show, for instance that iOS asks for full access.
	init(clips: Clips, settings: Settings, notice: String, look: Look) {
		shelf = ClipShelf(clips: clips, settings: settings)
		empty = notice
		let layout = UICollectionViewFlowLayout()
		(layout.minimumInteritemSpacing, layout.minimumLineSpacing) = (PageView.gap, PageView.gap)
		layout.sectionInset = UIEdgeInsets(top: 0, left: PageView.gap, bottom: PageView.gap, right: PageView.gap)
		grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
		super.init(look: look, hint: Texts.Clips.search, buttons: [choose, sort, bin], footer: together)
		dress(choose, "checkmark.circle", Texts.Clips.choose, "clips-choose") { [weak self] in
			self?.endOrder()
			self?.shelf.choose()
			self?.fill()
		}
		dress(sort, "arrow.up.arrow.down", Texts.Clips.order, "clips-order") { [weak self] in self?.putInOrder() }
		dress(bin, "trash", "Vider", "clips-bin") { [weak self] in self?.askToEmpty() }
		together.distribution = .fillEqually
		grid.backgroundColor = .clear
		grid.register(Cell.self, forCellWithReuseIdentifier: Cell.id)
		grid.register(
			PageTitle.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: PageTitle.id)
		grid.dataSource = self
		grid.delegate = self
		grid.accessibilityIdentifier = "clips"
		fillBody(grid)
		showChoice()
		fill()
	}

	private func dress(_ button: UIButton, _ symbol: String, _ name: String, _ id: String, _ act: @escaping () -> Void) {
		var configuration = UIButton.Configuration.plain()
		configuration.image = UIImage(systemName: symbol)
		configuration.contentInsets = .zero
		configuration.baseForegroundColor = UIColor(look.palette.inkOnBack)
		button.configuration = configuration
		button.accessibilityLabel = name
		button.accessibilityIdentifier = id
		button.addAction(UIAction { _ in act() }, for: .touchUpInside)
		let width = button.widthAnchor.constraint(equalToConstant: PageView.target)
		width.priority = .required - 1
		width.isActive = true
	}

	override func fill() {
		if search != nil { endOrder() }
		sections = shelf.sections(asked)
		grid.backgroundView = shelf.notice(asked, empty: empty).map { notice($0) }
		(choose.isEnabled, bin.isEnabled) = (!shelf.isEmpty, !shelf.isEmpty)
		sort.isHidden = !shelf.hasOrder
		together.isHidden = shelf.foot(isSearching: search != nil) == .nothing
		grid.reloadData()
	}

	/// Writes the first text found.
	override func entered() { if let first = sections.first?.clips.first { give(shelf.take(first)) } }

	private func give(_ taken: ClipShelf.Taken) {
		switch taken {
		case .text(let text): onText?(text)
		case .picture(let picture): onPicture?(picture)
		}
	}

	private func change(_ act: (inout ClipShelf) -> Void) {
		act(&shelf)
		onChange?(shelf.clips)
		fill()
	}

	// ======= Several together =======

	private func showChoice() {
		for view in together.arrangedSubviews { view.removeFromSuperview() }
		switch shelf.foot(isSearching: false) {
		case .nothing: break
		case .back:
			together.addArrangedSubview(
				button("arrow.uturn.backward", Texts.Clips.back, id: "clips-back") { [weak self] in
					self?.shelf.leaveParts()
					self?.fill()
				})
		case .orderDone:
			together.addArrangedSubview(
				button("checkmark", Texts.Clips.orderDone, id: "clips-order-done") { [weak self] in
					self?.endOrder()
					self?.fill()
				})
		case .choice(let paste, let join):
			together.addArrangedSubview(
				worded(paste, "clips-paste") { [weak self] in if let pasted = self?.shelf.pasted { self?.onText?(pasted) } })
			together.addArrangedSubview(
				worded(join, "clips-join") { [weak self] in if let join = self?.shelf.changeJoin() { self?.onJoin?(join) } })
		}
	}

	private func worded(_ title: String, _ id: String, _ act: @escaping () -> Void) -> UIButton {
		var configuration = UIButton.Configuration.plain()
		configuration.title = title
		configuration.titleLineBreakMode = .byTruncatingTail
		configuration.baseForegroundColor = UIColor(look.palette.inkOnBack)
		let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in act() })
		button.accessibilityIdentifier = id
		return button
	}

	// ======= Names and order =======

	/// Asks how to call a copy. The list shows it alone meanwhile.
	private func name(_ clip: Clips.Clip) {
		ask(Texts.Clips.name, clip.name ?? "") { [weak self] name in self?.change { $0.name(clip, name) } }
		// Opening the question ends the one before it.
		_ = shelf.act(.name, on: clip)
		fill()
	}

	override func close() {
		shelf.endName()
		super.close()
	}

	/// Shows the pinned copies as lines to move, in place of the cards until the user is done.
	private func putInOrder() {
		guard let lines = shelf.order() else { return }
		let list = ClipOrder(lines, look: look)
		list.onMove = { [weak self] id, place in
			guard let self else { return }
			shelf.move(id, to: place)
			onChange?(shelf.clips)
		}
		order = list
		fillBody(list)
		fill()
	}

	private func endOrder() {
		order?.removeFromSuperview()
		order = nil
		shelf.endOrder()
	}

	// ======= Emptying =======

	/// Says the room the copies take, and asks which ones go.
	private func askToEmpty() {
		endOrder()
		fill()
		let column = UIStackView()
		column.axis = .vertical
		column.distribution = .fillEqually
		let format = ByteCountFormatter()
		format.countStyle = .file
		let title = UILabel()
		title.text = "\(shelf.clips.all.count) copies, \(format.string(fromByteCount: Int64(ClipStore.files.weight(shelf.clips))))"
		title.textAlignment = .center
		title.textColor = UIColor(look.palette.inkOnBack)
		column.addArrangedSubview(title)
		func answer(_ text: String, _ id: String, _ act: @escaping () -> Void) {
			column.addArrangedSubview(
				worded(text, id) { [weak column] in
					column?.removeFromSuperview()
					act()
				})
		}
		if shelf.hasPictures {
			answer(Texts.Clips.clearImages, "clips-empty-pictures") { [weak self] in self?.change { $0.forgetPictures() } }
		}
		answer(Texts.Clips.clear, "clips-empty") { [weak self] in
			ClipStore.files.forgetDamaged(Date())
			self?.change { $0.clear() }
		}
		answer(Texts.Clips.clearNothing, "clips-empty-not") {}
		column.backgroundColor = UIColor(look.palette.back)
		fillBody(column)
	}

	// ======= Cards =======

	/// A picture as small as its card.
	private func image(_ face: ClipShelf.Face) -> UIImage? {
		face.picture.flatMap { ClipStore.small($0, side: PageView.target * 1.5 * max(1, traitCollection.displayScale)) }
	}

	private func act(_ act: ClipShelf.Act, on clip: Clips.Clip) {
		if act == .name || act == .rename { return name(clip) }
		if shelf.act(act, on: clip) { onChange?(shelf.clips) }
		fill()
	}

	private func button(_ act: ClipShelf.Act, of clip: Clips.Clip) -> UIView {
		let (symbol, name, id) = ClipPage.said(act)
		return button(symbol, name, id: id) { [weak self] in self?.act(act, on: clip) }
	}

	private static func said(_ act: ClipShelf.Act) -> (symbol: String, name: String, id: String) {
		switch act {
		case .pin: return ("pin", "Épingler", "clip-pin")
		case .unpin: return ("pin.slash", Texts.Clips.unpin, "clip-pin")
		case .show: return ("eye", "Afficher", "clip-show")
		case .parts: return ("text.magnifyingglass", Texts.Clips.pastePart, "clip-parts")
		case .name: return ("character.cursor.ibeam", "Nommer", "clip-name")
		case .rename: return ("character.cursor.ibeam", Texts.Clips.rename, "clip-name")
		case .forget: return ("trash", Texts.Clips.forget, "clip-forget")
		case .back: return ("xmark", Texts.Clips.backToOne, "clip-back")
		}
	}

	// ======= List =======

	func numberOfSections(in collectionView: UICollectionView) -> Int { sections.count }

	func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { sections[section].clips.count }

	func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
		let cell = collectionView.dequeueReusableCell(withReuseIdentifier: Cell.id, for: indexPath) as! Cell
		let clip = sections[indexPath.section].clips[indexPath.item]
		let face = shelf.face(clip)
		let actions = shelf.isOpen(clip) ? shelf.acts(clip).map { button($0, of: clip) } : nil
		cell.show(face, image: image(face), lines: shelf.style == .cards ? ClipPage.cardLines : 1, look: look, actions: actions) { [weak self] in
			self?.shelf.open(clip)
			self?.fill()
		}
		let spoken: [ClipShelf.Act] = shelf.foot(isSearching: false) == .back ? [] : [clip.isPinned ? .unpin : .pin, .forget]
		cell.accessibilityCustomActions = spoken.map { act in
			UIAccessibilityCustomAction(name: ClipPage.said(act).name) { [weak self] _ in
				self?.act(act, on: clip)
				return true
			}
		}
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
		let columns = shelf.style == .cards ? max(1, floor((room + PageView.gap) / (ClipPage.cardWidth + PageView.gap))) : 1
		let width = floor((room - (columns - 1) * PageView.gap) / columns)
		let isCard = shelf.style == .cards
		// What can be done with a copy takes the whole line: each button keeps the size a finger needs.
		let isOpen = shelf.isOpen(sections[indexPath.section].clips[indexPath.item])
		return CGSize(width: isOpen ? room : width, height: isCard ? CGFloat(ClipPage.cardLines) * ClipPage.lineHeight + 2 * PageView.gap : PageView.target)
	}

	func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
		collectionView.deselectItem(at: indexPath, animated: false)
		if let taken = shelf.tap(sections[indexPath.section].clips[indexPath.item]) { return give(taken) }
		fill()
	}
}
