// apps/ergoptia/src/ios/src/keyboard/OfferView.swift

import KeyboardCore
import UIKit

/// One offer of the bar: its text, after the key that would write it right now.
final class OfferView: UIControl {
	private enum Size {
		static let text = CGFloat(Tuning.Bar.text)
		/// What stands at both sides of the text, and the least of it once the offer is cut.
		static let margin = CGFloat(Tuning.Bar.margin)
		static let leastMargin = CGFloat(Tuning.Bar.leastMargin)
		/// The width of the part of the key, and of a sign alone.
		static let part = CGFloat(Tuning.Bar.part)
		static let sign = CGFloat(Tuning.Bar.sign)
		/// How far a small key stands from the edges of its offer, and how round it may be.
		static let capInset = CGFloat(Tuning.Bar.capInset)
		static let capCorner = CGFloat(Tuning.Bar.capCorner)
		static let capShadow = CGFloat(Tuning.Bar.capShadow)
		/// The ring of an offer the light is on.
		static let lit = CGFloat(Tuning.Bar.lit)
	}

	private var onHold: (() -> Void)?

	/// Gives a long press something to do, under this name for VoiceOver.
	func hold(_ name: String, _ action: @escaping () -> Void) {
		onHold = action
		addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(held)))
		accessibilityCustomActions = [
			UIAccessibilityCustomAction(name: name) { [weak self] _ in
				self?.onHold?()
				return true
			}
		]
	}

	@objc private func held(_ gesture: UILongPressGestureRecognizer) { if gesture.state == .began { onHold?() } }

	let tip: Tip
	private let look: Look
	private let key: BarChoices.TipKey
	/// Whether the star writes it, or Space; nil when only a tap does.
	private let isStar: Bool?
	/// The abbreviation it comes from.
	private let recalled: String

	init(tip: Tip, look: Look, choices: BarChoices) {
		(self.tip, self.look, key) = (tip, look, choices.tipKey)
		// Only what a key writes right now shows that key: the star before a hotstring, Space before a correction.
		if case .hotstring(let left) = tip.kind, choices.recalls {
			recalled = "\(tip.removed)\(left) → "
			isStar = nil
		} else {
			recalled = ""
			isStar = tip.writer.map { $0 == .star }
		}
		super.init(frame: .zero)
		isOpaque = false
		contentMode = .redraw
		layer.contentsFormat = .RGBA8Uint
		isAccessibilityElement = true
		accessibilityTraits = .button
		accessibilityLabel = tip.label
		accessibilityIdentifier = "tip"
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("no storyboard here") }

	override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.6 : 1 } }

	/// Whether the light of the writing with one button is on it.
	var isLit = false { didSet { if isLit != oldValue { setNeedsDisplay() } } }

	/// The room of the key at the left of the text.
	private func signWidth(_ height: CGFloat) -> CGFloat {
		if isStar == nil { return 0 }
		return key.isPart ? Size.part : key.isCap ? height - Size.capInset : Size.sign
	}

	private func written(_ text: String, _ ink: Tone) -> NSAttributedString {
		let style = NSMutableParagraphStyle()
		style.lineBreakMode = .byTruncatingTail
		return NSAttributedString(
			string: text, attributes: [.font: UIFont.systemFont(ofSize: Size.text), .foregroundColor: UIColor(ink), .paragraphStyle: style])
	}

	private func text(_ dress: Palette.Dress) -> NSAttributedString {
		let text = NSMutableAttributedString(attributedString: written(recalled, look.palette.dim))
		let (typed, left) = tip.parts
		text.append(written(typed, dress.ink))
		if !left.isEmpty { text.append(written(left, look.palette.left(on: dress))) }
		return text
	}

	/// The drawing of a small offer.
	private var symbol: UIImage? {
		UIImage(systemName: tip.kind == .refuse ? "xmark" : "doc.on.clipboard")?
			.withTintColor(UIColor(look.palette.dress(.character).ink), renderingMode: .alwaysOriginal)
	}

	/// What it takes to show everything, in a bar of this height.
	func width(_ height: CGFloat) -> CGFloat {
		if tip.isSmall { return max(height, CGFloat(BarChoices.button)) }
		return ceil(signWidth(height) + text(look.palette.dress(.character)).size().width + 2 * Size.margin)
	}

	override func draw(_ rect: CGRect) {
		let palette = look.palette
		let dress = isStar.map { palette.offer(isStar: $0, isLight: key.isLight) }
		let plain = palette.dress(.character)
		let whole = key.isLight ? dress ?? plain : plain
		let corner = min(look.tipCorner, bounds.height / 2)
		let shape = UIBezierPath(roundedRect: bounds, cornerRadius: corner)
		(dress != nil && key.isLight ? UIColor(whole.fill) : look.seen(whole.fill)).setFill()
		shape.fill()
		let side = signWidth(bounds.height)
		if let dress, let isStar { drawKey(dress, isStar, side, in: shape, corner) }
		if let edge = palette.edge(of: whole.fill) {
			let inset = look.edgeWidth / 2
			let line = UIBezierPath(roundedRect: bounds.insetBy(dx: inset, dy: inset), cornerRadius: max(0, corner - inset))
			line.lineWidth = look.edgeWidth
			UIColor(edge).setStroke()
			line.stroke()
		}
		if isLit {
			let inset = Size.lit / 2
			let ring = UIBezierPath(roundedRect: bounds.insetBy(dx: inset, dy: inset), cornerRadius: max(0, corner - inset))
			ring.lineWidth = Size.lit
			UIColor(palette.mark).setStroke()
			ring.stroke()
		}
		if tip.isSmall, let symbol {
			let size = symbol.size
			return symbol.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
		}
		let text = text(whole)
		let box = text.size()
		let room = bounds.width - side - 2 * Size.leastMargin
		let width = min(ceil(box.width), room)
		text.draw(
			with: CGRect(x: side + (bounds.width - side - width) / 2, y: (bounds.height - box.height) / 2, width: width, height: box.height),
			options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
	}

	private func drawKey(_ dress: Palette.Dress, _ isStar: Bool, _ side: CGFloat, in shape: UIBezierPath, _ corner: CGFloat) {
		var center = CGPoint(x: side / 2, y: bounds.midY)
		if key.isPart, let context = UIGraphicsGetCurrentContext() {
			context.saveGState()
			shape.addClip()
			UIColor(dress.fill).setFill()
			context.fill(CGRect(x: 0, y: 0, width: side, height: bounds.height))
			UIColor(look.palette.line(on: dress)).setFill()
			context.fill(CGRect(x: side - 1, y: 0, width: 1, height: bounds.height))
			context.restoreGState()
		} else if key.isCap {
			let cap = CGRect(
				x: Size.capInset, y: Size.capInset, width: side - Size.capInset, height: bounds.height - 2 * Size.capInset - Size.capShadow)
			let round = min(corner, cap.height * Size.capCorner)
			UIColor(look.palette.under(dress)).setFill()
			UIBezierPath(roundedRect: cap.offsetBy(dx: 0, dy: Size.capShadow), cornerRadius: round).fill()
			UIColor(dress.fill).setFill()
			UIBezierPath(roundedRect: cap, cornerRadius: round).fill()
			center = CGPoint(x: cap.midX, y: cap.midY)
		} else {
			center.x = Size.margin / 2 + side / 2
		}
		let sign = written(isStar ? Hotstrings.magic : KeySign.space, dress.ink)
		let box = sign.size()
		sign.draw(at: CGPoint(x: center.x - box.width / 2, y: center.y - box.height / 2))
	}
}
