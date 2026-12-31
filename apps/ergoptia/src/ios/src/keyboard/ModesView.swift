// apps/ergoptia/src/ios/src/keyboard/ModesView.swift

import KeyboardCore
import UIKit

/// The modes of the keyboard over the keys, each with its picture, then the way to its sizes: one press opens it, one
/// press chooses.
final class ModesView: UIView {
	private static let gap = CGFloat(ModeData.Drawn.gap)
	/// The least width of a tile whose name stays readable.
	private static let least = CGFloat(ModeData.Drawn.tileLeast)

	var onMode: ((KeyboardMode) -> Void)?
	var onResize: (() -> Void)?
	var onClose: (() -> Void)?
	private let look: Look
	private let rows = UIStackView()
	private var tiles: [UIView] = []
	private var columns = 0

	/// - Parameters:
	///   - hasThumbs: Whether two halves fit on this screen.
	init(look: Look, stand: Stand, hasThumbs: Bool) {
		self.look = look
		super.init(frame: .zero)
		backgroundColor = UIColor(look.palette.back)
		accessibilityViewIsModal = true
		accessibilityIdentifier = "modes"
		for mode in KeyboardMode.allCases {
			let choice = tile(
				ModePicture.image(mode, isWide: stand.posture.isWide), mode.name, id: "mode-\(mode.rawValue)", isChosen: mode == stand.mode,
				isFaint: mode == .thumbs && !hasThumbs) { [weak self] in self?.onMode?(mode) }
			if mode == .thumbs, !hasThumbs { choice.accessibilityHint = ModeData.Texts.noThumbs }
			if mode == .float { choice.accessibilityHint = ModeData.Texts.noFloat }
			tiles.append(choice)
		}
		let sign = UIImage(systemName: "arrow.up.left.and.arrow.down.right", withConfiguration: UIImage.SymbolConfiguration(textStyle: .title1))
		tiles.append(tile(sign, ModeData.Texts.resize, id: "mode-resize") { [weak self] in self?.onResize?() })
		rows.axis = .vertical
		rows.distribution = .fillEqually
		rows.spacing = ModesView.gap
		rows.translatesAutoresizingMaskIntoConstraints = false
		addSubview(rows)
		let edges = [
			rows.leftAnchor.constraint(equalTo: leftAnchor, constant: ModesView.gap), rightAnchor.constraint(equalTo: rows.rightAnchor, constant: ModesView.gap),
			rows.topAnchor.constraint(equalTo: topAnchor, constant: ModesView.gap), bottomAnchor.constraint(equalTo: rows.bottomAnchor, constant: ModesView.gap)
		]
		// The list first has no size at all, against which these must not break.
		for edge in edges { edge.priority = .required - 1 }
		NSLayoutConstraint.activate(edges)
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("no storyboard here") }

	/// Leaves the list as the gesture of VoiceOver asks.
	override func accessibilityPerformEscape() -> Bool {
		onClose?()
		return true
	}

	override func layoutSubviews() {
		super.layoutSubviews()
		let fit = max(1, min(tiles.count, Int(bounds.width / ModesView.least)))
		// Six tiles on one line, on two or on three: no line is then left with a hole.
		let columns = [6, 3, 2, 1].first { $0 <= fit } ?? 1
		guard columns != self.columns else { return }
		self.columns = columns
		for row in rows.arrangedSubviews { row.removeFromSuperview() }
		for start in stride(from: 0, to: tiles.count, by: columns) {
			let row = UIStackView(arrangedSubviews: Array(tiles[start..<min(start + columns, tiles.count)]))
			row.distribution = .fillEqually
			row.spacing = ModesView.gap
			// The hand and the side of a mode are those of the screen, whatever the direction of the language.
			row.semanticContentAttribute = .forceLeftToRight
			rows.addArrangedSubview(row)
		}
	}

	private func tile(
		_ image: UIImage?, _ name: String, id: String, isChosen: Bool = false, isFaint: Bool = false, _ act: @escaping () -> Void
	) -> UIView {
		let dress = look.palette.dress(.shift, isActive: isChosen)
		var configuration = UIButton.Configuration.filled()
		configuration.image = image
		configuration.imagePlacement = .top
		configuration.imagePadding = ModesView.gap / 2
		configuration.contentInsets = .init(top: 2, leading: 2, bottom: 2, trailing: 2)
		configuration.baseBackgroundColor = UIColor(dress.fill)
		configuration.baseForegroundColor = UIColor(dress.ink)
		configuration.background.cornerRadius = look.corner
		var text = AttributedString(name)
		text.font = .preferredFont(forTextStyle: .footnote)
		configuration.attributedTitle = text
		configuration.titleLineBreakMode = .byTruncatingTail
		let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in act() })
		button.titleLabel?.adjustsFontSizeToFitWidth = true
		button.maximumContentSizeCategory = .extraExtraLarge
		if isFaint { button.alpha = CGFloat(ModeData.Drawn.faint) / 100 }
		if isChosen { button.accessibilityTraits.insert(.selected) }
		button.accessibilityLabel = name
		button.accessibilityIdentifier = id
		return button
	}
}
