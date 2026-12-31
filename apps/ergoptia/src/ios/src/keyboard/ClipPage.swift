// apps/ergoptia/src/ios/src/keyboard/ClipPage.swift

import KeyboardCore
import UIKit

/// The page of copies: a tap writes a text, or puts a picture back for the application to paste. The pinned ones come
/// first, a search finds one by its words or by what it is, and the button at the end of each opens what else can be done
/// with it. Several may be chosen and pasted together.
final class ClipPage: PageView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
	/// How the copies are shown, a setting both phones share.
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

		/// What a card shows.
		struct Face {
			let text: String
			var kind: String?
			var symbol: String?
			var image: UIImage?
			/// Its rank among those chosen to be pasted together.
			var rank: Int?
			var hasMore = true
		}

		/// - Parameter actions: What replaces the card once its button was pressed, or nil while it was not.
		func show(_ face: Face, lines: Int, look: Look, actions: [UIView]?, open: @escaping () -> Void) {
			self.open = open
			let dress = look.palette.dress(face.rank == nil ? .character : .shift, isActive: face.rank != nil)
			label.text = face.text
			label.numberOfLines = lines
			label.textColor = UIColor(dress.ink)
			picture.image = face.image
			picture.isHidden = face.image == nil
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
			accessibilityLabel = [face.symbol == "pin.fill" ? "Épinglé" : nil, face.kind, face.text].compactMap { $0 }.joined(separator: ", ")
		}
	}

	var onText: ((String) -> Void)?
	var onPicture: ((Clips.Picture) -> Void)?
	/// The copies changed: they are kept.
	var onChange: ((Clips) -> Void)?
	/// What stands between the copies pasted together was chosen.
	var onJoin: ((String) -> Void)?
	private var clips: Clips
	private let style: Style
	private let cleans, masks: Bool
	private var join: Int
	private let empty: String
	private var sections: [(title: String, clips: [Clips.Clip])] = []
	/// The copy whose actions are shown, the private ones shown in clear, and the text whose parts take the place of the list.
	private var opened: String?
	private var unmasked = Set<String>()
	private var whole: String? { didSet { showChoice() } }
	/// Those chosen to be pasted together, in their order; nil while none is being chosen.
	private var chosen: [String]? { didSet { showChoice() } }
	private let grid: UICollectionView
	private let choose = UIButton(type: .system)
	private let sort = UIButton(type: .system)
	private let bin = Bin(type: .system)
	private let together = UIStackView()
	/// The pinned copies while the user puts them in order, and the copy being named.
	private var order: ClipOrder? { didSet { showChoice() } }
	private var named: String?
	/// What was just emptied, while it can be taken back.
	private struct Undo {
		let mark: UUID
		let said: String
		let board: (@MainActor () -> Void)?
		let isDone: Bool
	}
	private var undo: Undo? { didSet { showChoice() } }

	/// The bin, which a finger finds a little beyond its edges.
	private final class Bin: UIButton {
		static let least = CGFloat(Tuning.Clips.touch)

		override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
			bounds.insetBy(dx: min(0, (bounds.width - Bin.least) / 2), dy: min(0, (bounds.height - Bin.least) / 2)).contains(point)
		}
	}

	/// - Parameter notice: What to say when there is nothing to show, for instance that iOS asks for full access.
	init(clips: Clips, settings: Settings, notice: String, look: Look) {
		(self.clips, empty) = (clips, notice)
		style = Style(rawValue: settings.text("clipStyle")) ?? .cards
		(cleans, masks) = (settings.flag("clipClean"), settings.flag("clipSensitiveMask"))
		join = clips.rules.joins.firstIndex { $0.id == settings.text("clipJoin") } ?? 0
		let layout = UICollectionViewFlowLayout()
		(layout.minimumInteritemSpacing, layout.minimumLineSpacing) = (PageView.gap, PageView.gap)
		layout.sectionInset = UIEdgeInsets(top: 0, left: PageView.gap, bottom: PageView.gap, right: PageView.gap)
		grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
		super.init(look: look, hint: Texts.Clips.search, buttons: [choose, sort, bin], footer: together)
		dress(choose, "checkmark.circle", Texts.Clips.choose, "clips-choose") { [weak self] in
			self?.endOrder()
			self?.chosen = self?.chosen == nil ? [] : nil
			self?.fill()
		}
		dress(sort, "arrow.up.arrow.down", Texts.Clips.order, "clips-order") { [weak self] in self?.putInOrder() }
		dress(bin, "trash", Texts.Clips.empty, "clips-bin") { [weak self] in self?.empty(hasBoard: true) { $0.clear() } }
		bin.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(held)))
		bin.accessibilityCustomActions = [
			UIAccessibilityCustomAction(name: Texts.Clips.emptyAll) { [weak self] _ in
				self?.empty(hasBoard: true) { $0.clear(withPinned: true) }
				return true
			}
		]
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
		let found = clips.found(asked)
		let pinned = found.filter(\.isPinned)
		let others = found.filter { !$0.isPinned }
		if let whole {
			sections = [(Texts.Clips.parts, clips.rules.parts(of: whole).map { Clips.Clip(part: $0.text) })]
		} else if let named {
			sections = [(Texts.Clips.named, clips.all.filter { $0.id == named })]
		} else if style == .days {
			sections = pinned.isEmpty ? [] : [("Épinglés", pinned)]
			for clip in others {
				let day = ClipPage.day(clip.at)
				if sections.last?.title == day { sections[sections.count - 1].clips.append(clip) } else { sections.append((day, [clip])) }
			}
		} else {
			sections = [("", found)]
		}
		if search != nil { endOrder() }
		let isEmpty = whole == nil && found.isEmpty
		grid.backgroundView = isEmpty ? notice(asked.isEmpty ? empty : Texts.Clips.noneWith.with("asked", asked)) : nil
		choose.isEnabled = !clips.all.isEmpty
		// One alone has no order.
		sort.isHidden = clips.pinned.count < 2
		together.isHidden = (chosen == nil && whole == nil && order == nil && undo == nil) || search != nil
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
	override func entered() { if let first = sections.first?.clips.first { take(first) } }

	private func given(_ clip: Clips.Clip) -> String { cleans && clip.isSensitive != true ? clips.rules.clean(clip.text) : clip.text }

	private func take(_ clip: Clips.Clip) { if let picture = clip.picture { onPicture?(picture) } else { onText?(given(clip)) } }

	private func change(_ act: (inout Clips) -> Void) {
		act(&clips)
		opened = nil
		onChange?(clips)
		fill()
	}

	// ======= Several together =======

	private func showChoice() {
		for view in together.arrangedSubviews { view.removeFromSuperview() }
		if whole != nil {
			return together.addArrangedSubview(
				button("arrow.uturn.backward", Texts.Clips.back, id: "clips-back") { [weak self] in
					self?.whole = nil
					self?.fill()
				})
		}
		if order != nil {
			return together.addArrangedSubview(
				button("checkmark", Texts.Clips.orderDone, id: "clips-order-done") { [weak self] in
					self?.endOrder()
					self?.fill()
				})
		}
		if let undo {
			let label = UILabel()
			label.text = undo.said
			label.textAlignment = .center
			label.adjustsFontSizeToFitWidth = true
			label.textColor = UIColor(look.palette.inkOnBack)
			together.addArrangedSubview(label)
			if undo.isDone { together.addArrangedSubview(plain("Annuler", "clips-undo") { [weak self] in self?.takeBack() }) }
			return
		}
		guard let chosen else { return }
		let joins = clips.rules.joins
		let texts = chosen.compactMap { id in clips.all.first { $0.id == id } }.map(given)
		for (title, id, act) in [
			(texts.isEmpty ? Texts.Clips.pick : "Coller (\(texts.count))", "clips-paste", { [weak self] in
				if !texts.isEmpty { self?.onText?(texts.joined(separator: joins[self?.join ?? 0].text)) }
			}),
			(joins[join].name, "clips-join", { [weak self] in
				guard let self else { return }
				join = (join + 1) % joins.count
				onJoin?(joins[join].id)
				showChoice()
			})
		] as [(String, String, () -> Void)] {
			together.addArrangedSubview(plain(title, id, act))
		}
	}

	// ======= Names and order =======

	/// Asks how to call a copy. The list shows it alone meanwhile.
	private func name(_ clip: Clips.Clip) {
		opened = nil
		ask(Texts.Clips.name, clip.name ?? "") { [weak self] name in self?.change { $0.name(clip.id, name) } }
		named = clip.id
		fill()
	}

	override func close() {
		named = nil
		super.close()
	}

	/// Shows the pinned copies as lines to move, in place of the cards until the user is done.
	private func putInOrder() {
		guard order == nil else { return }
		(whole, chosen, opened) = (nil, nil, nil)
		let list = ClipOrder(
			clips.pinned.map { .init(id: $0.id, text: face($0).text) }, look: look)
		list.onMove = { [weak self] id, place in
			guard let self else { return }
			clips.move(id, to: place)
			onChange?(clips)
		}
		order = list
		fillBody(list)
		fill()
	}

	private func endOrder() {
		guard let list = order else { return }
		list.removeFromSuperview()
		order = nil
	}

	// ======= Emptying =======

	/// Forgets some copies at once, and offers for some seconds to take it back.
	/// - Parameter hasBoard: Whether the clipboard of iOS goes too.
	private func empty(hasBoard: Bool, _ act: (inout Clips) -> Void) {
		close()
		endOrder()
		(whole, chosen) = (nil, nil)
		let had = clips.all.count
		let board = hasBoard ? ClipStore.emptyBoard(clips.all) : nil
		ClipStore.forgetDamaged(Date())
		change(act)
		let isDone = clips.all.count < had || board != nil
		let said = isDone ? Texts.Clips.emptied : Texts.Clips.emptyAlready
		let mark = UUID()
		undo = Undo(mark: mark, said: said, board: board, isDone: isDone)
		fill()
		UIAccessibility.post(notification: .announcement, argument: said)
		DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(Tuning.Clips.undoMs)) { [weak self] in
			if self?.undo?.mark == mark { self?.settle() }
		}
	}

	private func takeBack() {
		guard let undo else { return }
		self.undo = nil
		change { $0.restore() }
		undo.board?()
	}

	/// What went comes back no more: the files of its pictures go.
	private func settle() {
		guard undo != nil else { return }
		undo = nil
		change { $0.settle() }
	}

	override func didMoveToWindow() {
		super.didMoveToWindow()
		if window == nil { settle() }
	}

	@objc private func held(_ gesture: UILongPressGestureRecognizer) { if gesture.state == .began { askWhatGoes() } }

	/// Says the room the copies take, and offers what one touch leaves: the pinned ones too, or the pictures alone.
	private func askWhatGoes() {
		close()
		endOrder()
		fill()
		let column = UIStackView()
		column.axis = .vertical
		column.distribution = .fillEqually
		let format = ByteCountFormatter()
		format.countStyle = .file
		let title = UILabel()
		title.text = "\(clips.all.count) copies, \(format.string(fromByteCount: Int64(ClipStore.weight(clips))))"
		title.textAlignment = .center
		title.textColor = UIColor(look.palette.inkOnBack)
		column.addArrangedSubview(title)
		func answer(_ text: String, _ id: String, _ act: @escaping () -> Void) {
			let button = plain(text, id) { [weak column] in
				column?.removeFromSuperview()
				act()
			}
			column.addArrangedSubview(button)
		}
		if clips.all.contains(where: { $0.picture != nil && !$0.isPinned }) {
			answer(Texts.Clips.clearImages, "clips-empty-pictures") { [weak self] in self?.empty(hasBoard: false) { $0.clearPictures() } }
		}
		answer(Texts.Clips.emptyAll, "clips-empty-all") { [weak self] in self?.empty(hasBoard: true) { $0.clear(withPinned: true) } }
		answer(Texts.Clips.clearNothing, "clips-empty-not") {}
		column.backgroundColor = UIColor(look.palette.back)
		fillBody(column)
	}

	private func plain(_ text: String, _ id: String, _ act: @escaping () -> Void) -> UIButton {
		var configuration = UIButton.Configuration.plain()
		configuration.title = text
		configuration.titleLineBreakMode = .byTruncatingTail
		configuration.baseForegroundColor = UIColor(look.palette.inkOnBack)
		let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in act() })
		button.accessibilityIdentifier = id
		return button
	}

	// ======= Cards =======

	private func isMasked(_ clip: Clips.Clip) -> Bool { masks && clip.isSensitive == true && !unmasked.contains(clip.id) }

	private func face(_ clip: Clips.Clip) -> Cell.Face {
		let kind = clips.kind(clip)
		let name = kind == .text ? nil : clips.rules.name(kind)
		let rank = chosen?.firstIndex(of: clip.id).map { $0 + 1 }
		let symbol = clip.isPinned ? "pin.fill" : clip.isSensitive == true ? "lock.fill" : nil
		if let picture = clip.picture {
			let image = isMasked(clip) ? nil : ClipStore.small(picture, side: PageView.target * 1.5 * max(1, traitCollection.displayScale))
			return .init(text: clip.name ?? clips.rules.name(.image), symbol: symbol, image: image, rank: rank, hasMore: chosen == nil)
		}
		let line = (clip.name.map { "\($0) → " } ?? "") + given(clip).trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
		return .init(
			text: isMasked(clip) ? Clips.dots : line, kind: name, symbol: symbol, rank: rank, hasMore: chosen == nil && whole == nil)
	}

	private func actions(_ clip: Clips.Clip) -> [UIView] {
		var all = [
			button(clip.isPinned ? "pin.slash" : "pin", clip.isPinned ? Texts.Clips.unpin : "Épingler", id: "clip-pin") { [weak self] in
				self?.change { $0.pin(clip.id, !clip.isPinned) }
			}
		]
		if isMasked(clip) {
			all.append(
				button("eye", "Afficher", id: "clip-show") { [weak self] in
					self?.unmasked.insert(clip.id)
					self?.opened = nil
					self?.fill()
				})
		} else if clip.picture == nil, !clips.rules.parts(of: given(clip)).isEmpty {
			all.append(
				button("text.magnifyingglass", Texts.Clips.pastePart, id: "clip-parts") { [weak self] in
					guard let self else { return }
					(whole, opened) = (given(clip), nil)
					fill()
				})
		}
		all.append(button("character.cursor.ibeam", clip.name == nil ? "Nommer" : Texts.Clips.rename, id: "clip-name") { [weak self] in self?.name(clip) })
		return all + [
			button("trash", Texts.Clips.forget, id: "clip-forget") { [weak self] in self?.change { $0.remove(clip.id) } },
			button("xmark", Texts.Clips.backToOne, id: "clip-back") { [weak self] in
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
		let isOpen = opened == clip.id && whole == nil && chosen == nil
		cell.show(face(clip), lines: style == .cards ? ClipPage.cardLines : 1, look: look, actions: isOpen ? actions(clip) : nil) { [weak self] in
			self?.opened = clip.id
			self?.fill()
		}
		cell.accessibilityCustomActions = whole != nil ? nil : [
			UIAccessibilityCustomAction(name: clip.isPinned ? Texts.Clips.unpin : "Épingler") { [weak self] _ in
				self?.change { $0.pin(clip.id, !clip.isPinned) }
				return true
			},
			UIAccessibilityCustomAction(name: Texts.Clips.forget) { [weak self] _ in
				self?.change { $0.remove(clip.id) }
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
		// What can be done with a copy takes the whole line: each button keeps the size a finger needs.
		let isOpen = opened == sections[indexPath.section].clips[indexPath.item].id && chosen == nil && whole == nil
		return CGSize(width: isOpen ? room : width, height: isCard ? CGFloat(ClipPage.cardLines) * ClipPage.lineHeight + 2 * PageView.gap : PageView.target)
	}

	func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
		collectionView.deselectItem(at: indexPath, animated: false)
		let clip = sections[indexPath.section].clips[indexPath.item]
		guard chosen != nil else { return opened == clip.id ? () : take(clip) }
		// A picture is pasted alone.
		if clip.picture != nil { return }
		if let place = chosen?.firstIndex(of: clip.id) { chosen?.remove(at: place) } else { chosen?.append(clip.id) }
		fill()
	}
}
