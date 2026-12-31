// apps/ergoptia/src/ios/src/core/EditBlock.swift

/// The block that edits a text: which key does what, and where each stands (EditBlock.java). Lengths are in points; a place
/// goes up to its neighbors, and its key leaves a gap around.
public struct EditBlock {
	/// The settings: what a place does, how the block is drawn, on which side the clipboard is, and beside the letters.
	static let key = "editKey_"
	private static let style = "editStyle"
	private static let mirror = "editMirror"
	private static let beside = "editBeside"
	/// The two keys that no action replaces.
	static let select = "select"
	static let letters = "letters"

	/// What a key is for, which chooses its ground in each style.
	public enum Role: String {
		case quiet, key, strip, near, far, select, go
	}

	/// The ground of a key, or of what stands behind several.
	public enum Ground: String {
		case none, key, special, enter, pad, soft
	}

	/// A rectangle.
	public struct Box: Equatable {
		public let left, top, width, height: Double
		public var middle: (x: Double, y: Double) { (left + width / 2, top + height / 2) }

		func away(_ x: Double, _ y: Double) -> Double {
			let across = max(0, left - x, x - left - width), down = max(0, top - y, y - top - height)
			return across * across + down * down * 4
		}
	}

	/// One key.
	public struct Place: Equatable {
		public let id, does: String
		public let role: Role
		public let ground: Ground
		public let box: Box
		/// Whether nothing replaces what it does.
		public let isFixed: Bool
		public var isLetters: Bool { does == EditBlock.letters }
		public var isSelect: Bool { does == EditBlock.select }
		/// Whether it needs a selected text.
		public var needsSelection: Bool { BlockData.needsSelection.contains(does) }
		/// Whether its key says its name rather than showing a sign.
		public var isNamed: Bool { isFixed || BlockData.named.contains(does) }
		/// The side of its sign.
		public var sign: Int {
			switch role {
			case .near: return BlockData.Signs.near
			case .far: return BlockData.Signs.far
			case .strip: return BlockData.Signs.strip
			default: return BlockData.Signs.key
			}
		}
	}

	public let places: [Place]
	/// The ground of the keys that move the cursor, and those of the two rows of the middle, when they have one.
	public let pad: Box
	public let strips: [Box]
	public let padGround: Ground
	/// Whether the middle is a surface to slide on, where the arrows are only signs.
	public let slides: Bool

	/// - Parameters:
	///   - width: The room of the block.
	///   - height: That of the keys it stands for.
	public init(_ settings: Settings, width: Double, height: Double) {
		typealias Styles = BlockData.Styles
		let chosen = settings.text(EditBlock.style)
		// Nothing chosen but « comme le thème »: the style that suits the way the keys are drawn.
		let name = chosen.isEmpty ? BlockData.Looks.style[BlockData.Looks.id.firstIndex(of: settings.text("look"))!] : chosen
		let style = Styles.id.firstIndex(of: name)!
		let (margin, air) = (Double(BlockData.margin), Styles.air[style])
		let side = ((width - 2 * margin) * BlockData.side).rounded()
		let from = margin + side + air
		let middle = width - 2 * from
		let row = (height - 2 * air) / Double(BlockData.rows)
		let last = BlockData.rows - 1
		let isMirrored = settings.flag(EditBlock.mirror)
		let slides = Styles.slides[style]
		let pad = Box(left: from, top: row + air, width: middle, height: Double(last - 1) * row)
		let isLast = Box(left: from, top: height - row, width: middle, height: row)
		func cols(_ zone: String) -> Double { BlockData.Zones.cols[BlockData.Zones.id.firstIndex(of: zone)!] }
		// The arrows at the edges of the pad are as wide as a thumb needs, the middle has the rest.
		func inPad(_ col: Int, _ line: Int) -> Box {
			let (inset, corner) = (Double(BlockData.inset), Double(BlockData.corner))
			let (left, wide) = (pad.left + inset, pad.width - 2 * inset)
			let high = (pad.height - 2 * inset) / cols("pad")
			return Box(
				left: col == 0 ? left : col == 1 ? left + corner : left + wide - corner, top: pad.top + inset + Double(line) * high,
				width: col == 1 ? wide - 2 * corner : corner, height: high)
		}
		places = BlockData.Places.id.indices.compactMap { i in
			typealias Places = BlockData.Places
			let (id, zone, isFixed) = (Places.id[i], Places.zone[i], Places.fixed[i])
			let does = isFixed ? Places.does[i] : settings.text(EditBlock.key + id)
			let isBottom = zone == "bottom"
			// The surface that slides has no room for « Sélectionner » in its middle: it takes the last row.
			if does == KeyboardModel.nothing || slides && isBottom { return nil }
			let line = Int(Places.row[i])
			let top = Double(line) * row + (line == 0 ? 0 : line == last ? 2 * air : air)
			let box: Box
			if slides, does == EditBlock.select {
				box = isLast
			} else if zone == "left" || zone == "right" {
				box = Box(left: (zone == "left") != isMirrored ? margin : from + middle + air, top: top, width: side, height: row)
			} else if zone == "pad" {
				box = inPad(Int(Places.col[i]), line - 1)
			} else {
				let wide = middle / cols(zone)
				box = Box(left: from + Places.col[i] * wide, top: top, width: wide, height: row)
			}
			let ground = Styles.grounds[style][BlockData.roles.firstIndex(of: Places.role[i])!]
			return Place(
				id: id, does: does, role: Role(rawValue: Places.role[i])!, ground: Ground(rawValue: ground)!, box: box, isFixed: isFixed)
		}
		(self.pad, self.slides) = (pad, slides)
		padGround = Ground(rawValue: Styles.pad[style])!
		strips = Styles.strips[style] ? [Box(left: from, top: 0, width: middle, height: row), isLast] : []
	}

	/// The key under a point; the nearest one between two, nil where no key is near.
	public func place(at x: Double, _ y: Double) -> Place? {
		var (best, least): (Place?, Double) = (nil, 2 * Double(BlockData.inset * BlockData.inset))
		// Two places share their edge: it belongs to the second one.
		for place in places where place.box.away(x, y) <= least { (best, least) = (place, place.box.away(x, y)) }
		return best
	}


	/// Whether a finger that begins here moves the cursor when it slides.
	public func isOnPad(_ x: Double, _ y: Double) -> Bool { pad.away(x, y) == 0 }

	/// How wide the block is beside the letters, or 0 when it takes their place, for a keyboard this wide.
	public static func beside(_ settings: Settings, width: Double) -> Double {
		width >= Double(BlockData.beside + BlockData.letters) && settings.flag(beside) ? Double(BlockData.beside) : 0
	}

	/// Whether the clipboard is at the right, and the block at the left of the letters.
	public static func isMirrored(_ settings: Settings) -> Bool { settings.flag(mirror) }
}

/// How a key of the block looks, and what it says (EditBlockView.java). iOS lets no keyboard select a text: the keys that
/// would are gray, at their place, and say why.
public struct EditKeyLook {
	/// What the key does; nil for the one that goes back to the letters.
	public let deed: HeldLayer.Deed?
	public let sign: SignPath?
	/// What is written on it, when it has no sign.
	public let text: String?
	/// Nil for a key that lets what is behind it be seen.
	public let fill: Tone?
	public let ink: Tone
	/// Why it does nothing now.
	public let why: String?
	/// What a screen reader says.
	public let spoken: String

	/// - Parameter hasSelection: Whether a text is selected in the field.
	public init(_ place: EditBlock.Place, _ block: EditBlock, _ palette: Palette, _ book: LayerBook, hasSelection: Bool, isPressed: Bool) {
		let layer = book.layer
		// « Sélectionner » would make each move select: it can do what the first of them can.
		let deed = place.isLetters ? nil : layer.deed(doing: place.isSelect ? BlockData.selecting : place.does)
		var (why, sign): (String?, SignPath?) = (nil, place.isNamed ? nil : book.signs[place.does])
		if case .refused(let reason, _)? = deed { why = layer.says(reason) } else if place.needsSelection, !hasSelection { why = BlockData.Texts.empty }
		let name = place.isLetters ? BlockData.Texts.letters : place.isSelect ? BlockData.Texts.select : layer.name(.act(place.does, repeats: false))
		if sign == nil, !place.isNamed { sign = book.signs[layer.move(place.does)] }
		(self.deed, self.why, self.sign) = (deed, why, sign)
		text = sign == nil ? name : nil
		spoken = [place.isLetters ? BlockData.Texts.lettersSaid : name, why].compactMap { $0 }.joined(separator: ". ")
		let own = EditKeyLook.tone(place.ground, palette)
		fill = isPressed ? palette.pressed : own
		let isInPad = block.isOnPad(place.box.middle.x, place.box.middle.y)
		let behind = isInPad ? EditKeyLook.tone(block.padGround, palette) : place.role == .strip && !block.strips.isEmpty ? palette.special : nil
		let ground = fill ?? behind ?? palette.back
		let read = palette.ink.readable(on: ground, Palette.textContrast)
		ink = why == nil ? read : read.mixed(with: ground, Tuning.LayerHold.off)
	}

	/// The color a ground is named after, or nil for none.
	public static func tone(_ ground: EditBlock.Ground, _ palette: Palette) -> Tone? {
		let pad = palette.back.mixed(with: palette.key, BlockData.Mixes.pad)
		switch ground {
		case .none: return nil
		case .key: return palette.key
		case .special: return palette.special
		case .enter: return palette.dress(.enter).fill
		case .pad: return pad
		case .soft: return pad.mixed(with: palette.ink, BlockData.Mixes.soft)
		}
	}

	/// The points that say where to slide, paler away from the middle: how far each is from there, and its color.
	public static func dots(_ block: EditBlock, _ palette: Palette) -> [(x: Double, y: Double, tone: Tone)] {
		guard block.slides, let fill = tone(block.padGround, palette) else { return [] }
		let ink = palette.dim.readable(on: fill, Palette.edgeContrast)
		let (apart, reach) = (Double(BlockData.Dots.apart), Double(BlockData.Dots.reach))
		let most = Int(reach / apart)
		return (-most...most).flatMap { i in
			(-most...most).compactMap { j in
				let (x, y) = (Double(i) * apart, Double(j) * apart)
				let far = (x * x + y * y).squareRoot()
				return far > reach ? nil : (x, y, ink.mixed(with: fill, far / reach / 2))
			}
		}
	}
}
