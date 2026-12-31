// apps/ergoptia/src/ios/src/core/Board.swift

/// A key where it stands, in key units: the view scales them.
public struct Key: Sendable {
	public let kind: KeyKind
	/// The place of the key on a computer keyboard, for those the layout writes.
	public var code: String?
	/// What a key writes by itself, and what is drawn on it when that differs.
	public var text: String?
	public var label: String?
	public var x: Float
	public var y: Float
	public var width: Float
	public var height: Float = 1
	/// What is left empty before it: a touch there does nothing.
	public var freed: Float = 0

	init(kind: KeyKind, code: String?, text: String?, x: Float, y: Float, width: Float) {
		(self.kind, self.code, self.text) = (kind, code, text)
		(self.x, self.y, self.width) = (x, y, width)
	}

	/// A button outside the board that does what a key does.
	public init(kind: KeyKind) { self.init(kind: kind, code: nil, text: nil, x: 0, y: 0, width: 1) }
}

/// Where every key goes, as the Android keyboard places them.
public struct Board: Sendable {
	/// Two keys this near each other, in keys, stand side by side.
	private static let touching = Float(Tuning.Board.touching)

	/// Leaves this much of a key empty before each Backspace that has a key at its left, never more than half of it.
	mutating func free(_ gap: Float) {
		if gap <= 0 { return }
		for (at, back) in keys.enumerated() where back.kind == .back {
			guard keys.contains(where: { $0.y == back.y && abs($0.x + $0.width - back.x) < Board.touching }) else { continue }
			let freed = min(gap, back.width / 2)
			keys[at].freed = freed
			keys[at].x += freed
			keys[at].width -= freed
		}
	}

	/// Puts side by side the two arrows that share one key where the rows are too low for a finger, as on a phone on its
	/// side: each is then narrower but as high as the others.
	/// - Parameters:
	///   - unit: The width of a key, in points.
	///   - row: The height of a row, in points.
	mutating func part(unit: Float, row: Float) {
		let least = Float(Tuning.Access.least)
		for up in keys.indices where keys[up].kind == .up && keys[up].height * row < least && keys[up].width * unit / 2 >= least {
			let high = keys[up]
			guard
				let down = keys.firstIndex(where: {
					$0.kind == .down && $0.x == high.x && abs(high.y + high.height - $0.y) < Board.touching
				})
			else { continue }
			for at in [up, down] {
				keys[at].y = high.y
				keys[at].height = 2 * high.height
				keys[at].width = high.width / 2
			}
			keys[down].x += high.width / 2
		}
	}

	/// What becomes of the rightmost column of letters, ^ and ¨ on many layouts.
	public enum LastColumn: String, CaseIterable, Sendable {
		case show, hide, third
		case thirdSwapped = "third-swapped"
		case left
		case leftSwapped = "left-swapped"
		case sides
		case sidesSwapped = "sides-swapped"
	}

	/// What becomes of the key between the two hands, on the layouts that use the key beside the left Shift.
	public enum MiddleKey: String, CaseIterable, Sendable {
		case right, center, inline, hide
	}

	/// What the user chose for a compact keyboard.
	public struct Shape: Sendable {
		/// The key units between the two hands; 0 leaves the keyboard whole.
		public var gap: Float = 0
		public var hasDigits = false
		public var row = ""
		public var last = LastColumn.show
		public var middle = MiddleKey.right
		/// The keys of a column before the letters and of one past them, from top to bottom: a row of
		/// thumb keys, « keyboard » for those a real keyboard has there, or nothing.
		public var before = ""
		public var beyond = ""
		/// What stands beside the digits: « layout= » and the key of the layout, thumb keys, or nothing.
		public var zero = ""
		/// The keys between the two hands: rows of thumb keys from top to bottom, « / » between them.
		public var center = ""
		/// What stays free at both sides of these keys, in key units; `gap` counts it.
		public var centerMargin: Float = 0
		/// Whether iOS shows no key of its own to change the keyboard: Apple then requires one.
		public var needsGlobe = false

		public init() {}
	}

	/// A key of a column keyboard: its place on a computer keyboard, where it stands, and its row.
	public struct Column: Sendable {
		let code: String
		let x: Float
		let y: Float
		let row: Float

		/// Reads « code x y row ».
		public init(_ text: String) throws {
			let fields = text.split(separator: " ")
			guard fields.count == 4, let x = Float(fields[1]), let y = Float(fields[2]), let row = Float(fields[3]) else {
				throw KeyboardDataError("boards: malformed key « \(text) »")
			}
			code = String(fields[0])
			self.x = x
			self.y = y
			self.row = row
		}
	}

	public private(set) var keys: [Key] = []
	public private(set) var width: Float = 0
	/// The height in key units; a column keyboard ends between two rows.
	public private(set) var height: Float = 0

	// The rows are those of shapes.json, which the tests hold them to.
	static let digits = codes(
		"Backquote Digit1 Digit2 Digit3 Digit4 Digit5 Digit6 Digit7 Digit8 Digit9 Digit0 Minus Equal")
	static let upper = codes("KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP BracketLeft BracketRight")
	static let home = codes("KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK KeyL Semicolon Quote Backslash")
	static let lower = codes("IntlBackslash KeyZ KeyX KeyC KeyV KeyB KeyN KeyM Comma Period Slash")
	/// The keys of a layout as a computer keyboard places them, but for those beyond its letters.
	public static var rows: [[String]] { [digits, upper, home, lower, ["Space"]] }
	/// Stands for the keys a real keyboard has at the side.
	static let asKeyboard = "keyboard"
	private static let ofLayout = "\(ThumbRow.ofLayout)="
	private static let leftKeys: [KeyKind] = [.tab, .caps, .shift]
	private static let rightKeys: [KeyKind] = [.back, .enter, .delete]
	static let signRows = [
		codes("1 2 3 4 5 6 7 8 9 0"),
		codes("@ # € % & - + ( ) /"),
		codes("* \" ' : ; ! ? « » …"),
		codes("_ = < > [ ] { } \\ |"),
		codes("~ ° ^ ` $ £ § · – —")
	]
	private static let signWidth = Float(Tuning.Board.signWidth)
	private static let signsRow = "even,page,emoji,space,word,back,enter"
	/// The columns of the left hand.
	private static let hand = Tuning.Board.hand
	/// The columns before those that only some layouts use.
	private static let core = Tuning.Board.core
	/// Space is at least this many keys wide, and a key at most this many units, so that Space takes what is left.
	private static let leastSpace = Float(Tuning.Board.leastSpace)
	private static let mostSame = Float(Tuning.Board.mostSame)
	/// The widest key of the row of letters that found no other place.
	private static let mostExtra = Float(Tuning.Board.mostExtra)

	private static func codes(_ text: String) -> [String] { text.split(separator: " ").map(String.init) }

	private init() {}

	private mutating func put(_ kind: KeyKind, _ x: Float, _ width: Float, code: String? = nil, text: String? = nil) {
		keys.append(Key(kind: kind, code: code, text: text, x: x, y: height, width: width))
		self.width = max(self.width, x + width)
	}

	private mutating func putLetter(_ code: String, _ x: Float, _ width: Float) {
		put(.character, x, width, code: code)
	}

	// ======= Big keys =======

	/// A board of big keys, which places its own.
	/// - Parameter gap: The columns between the two hands.
	static func big(_ big: BigBoard, gap: Float, isMirrored: Bool, needsGlobe: Bool) -> Board {
		var board = Board()
		board.keys = big.keys(gap: gap, isMirrored: isMirrored, needsGlobe: needsGlobe)
		(board.width, board.height) = (big.columns + (big.isHalved ? gap : 0), big.rows)
		return board
	}

	// ======= Letters only =======

	/// The letters only, each under the finger that types it on a full keyboard.
	/// With a gap the two hands stand apart: five columns on the left, the rest on the right.
	public static func compact(_ layout: Layout, _ shape: Shape) -> Board {
		var board = Board()
		let gap = shape.gap
		let isSplit = gap > 0
		func wanted(_ row: [String], _ range: Range<Int>, core: Int = Board.core) -> [String] {
			range.filter { layout.has(row[$0]) && ($0 < core || layout.isWanted(row[$0])) }.map { row[$0] }
		}
		func edge(_ row: [String]) -> String? { layout.isWanted(row[row.count - 1]) ? row.last : nil }
		let rows = [wanted(upper, 0..<11), wanted(home, 0..<11)]
		let edges = [edge(upper), edge(home)]
		/// Whether the layout types the lower row one key to the left.
		let isAngled = layout.isWanted(lower[0])
		let left = wanted(lower, (isAngled ? 0 : 1)..<(isAngled ? 5 : 6), core: lower.count)
		let right = wanted(lower, 6..<11, core: lower.count)
		let middle = isAngled && layout.has("KeyB") && shape.middle != .hide ? "KeyB" : nil
		let shift = isAngled && shape.middle == .center && !isSplit ? 1 : 0
		let showsLast = shape.last == .show && edges.contains { $0 != nil }
		var columns = max(rows[0].count, rows[1].count, hand + right.count) + shift
		if middle != nil, shape.middle != .center { columns = max(columns, core + 1 + shift) }
		if showsLast { columns += 1 }
		let whole = Float(columns)

		if shape.hasDigits { board.putDigits(layout, shape.zero, columns: columns, gap, isShifted: shift > 0) }
		for (row, last) in zip(rows, edges) {
			for (i, code) in row.enumerated() { board.putLetter(code, Float(i) + (i >= hand ? Float(shift) + gap : 0), 1) }
			if showsLast, let last { board.putLetter(last, whole - 1 + gap, 1) }
			board.height += 1
		}
		if shape.last == .show || shape.last == .hide {
			board.putLower(left, middle, right, shape, columns: columns, shift: shift, isAngled: isAngled)
		} else {
			board.putLower(left, middle, right, edges, shape, columns: columns)
		}
		board.height += 1
		let lead: Float = shape.before.isEmpty ? 0 : 1
		for i in board.keys.indices { board.keys[i].x += lead }
		board.width = lead + whole + gap
		board.putColumn(shape.before, layout, shape.hasDigits ? digits[0] : nil, leftKeys, x: 0)
		if !shape.beyond.isEmpty {
			board.putColumn(shape.beyond, layout, shape.hasDigits ? digits[12] : nil, rightKeys, x: board.width)
		}
		board.putExtra(layout, isWhole: false, isLastHidden: false)
		let thumb = Float(hand) + lead
		board.putThumbs(ThumbRow(shape.row), layout, shape, leftWidth: thumb, rightWidth: board.width - thumb - gap)
		return board
	}

	/// A column beside the letters: the last keys stand beside them, the first waits for the row of digits.
	private mutating func putColumn(_ column: String, _ layout: Layout, _ code: String?, _ usual: [KeyKind], x: Float) {
		if column.isEmpty { return }
		if column == Board.asKeyboard {
			for (i, kind) in usual.enumerated() {
				put(kind, x, 1)
				keys[keys.count - 1].y = height - Float(usual.count - i)
			}
			let isDrawn = keys.contains { $0.code == code }
			if let code, !isDrawn, layout.value(code, []) != nil {
				putLetter(code, x, 1)
				keys[keys.count - 1].y = 0
			}
			return
		}
		// « layout=Backquote,cut »: the key a computer has beside its 1, or the copied texts when it brings no new sign.
		var (own, column) = (nil as String?, column)
		if column.hasPrefix(Board.ofLayout), let end = column.firstIndex(of: ",") {
			own = String(column[..<end].dropFirst(Board.ofLayout.count))
			column = KeyKind.clips.rawValue + column[end...]
		}
		for (i, cell) in ThumbRow(column).parts.joined().reversed().prefix(Int(height)).enumerated() {
			if let own, code != nil, i == Int(height) - 1, brings(own, layout) {
				putLetter(own, x, 1)
				keys[keys.count - 1].y = 0
				continue
			}
			put(cell.kind, x, 1, text: cell.text)
			keys[keys.count - 1].label = cell.label
			keys[keys.count - 1].y = height - 1 - Float(i)
		}
	}

	/// Whether this key of the layout writes a sign that no key of the board has yet.
	private func brings(_ code: String, _ layout: Layout) -> Bool {
		guard let sign = layout.value(code, []), !sign.allSatisfy(\.isWhitespace) else { return false }
		return !keys.contains { $0.text == sign || $0.code.flatMap { layout.value($0, []) } == sign }
	}

	/// The row of digits, over the letters: what is left beside them goes to the next key of the layout, or to keys of the
	/// user's choice.
	private mutating func putDigits(_ layout: Layout, _ zero: String, columns: Int, _ gap: Float, isShifted: Bool) {
		let own = zero.hasPrefix(Board.ofLayout) ? String(zero.dropFirst(Board.ofLayout.count)) : nil
		let hasOwn = own.map(layout.has) ?? false
		let cells = own == nil ? Array(ThumbRow(zero).parts.joined()) : []
		let spare = isShifted ? 0 : min(columns - Board.core, hasOwn ? 1 : cells.count)
		let isAligned = hasOwn && spare > 0
		let left = gap > 0 || isAligned ? 1 : Float(columns - spare) / Float(Board.core)
		let right = gap > 0 && !isAligned ? Float(columns - spare - Board.hand) / Float(Board.core - Board.hand) : left
		if let own, isAligned {
			putLetter(own, Float(Board.core) + gap, 1)
			if columns > Board.core + 1, layout.has(Board.digits[12]) { putLetter(Board.digits[12], Float(Board.core + 1) + gap, 1) }
		}
		for (i, cell) in cells.prefix(max(0, spare)).enumerated() {
			put(cell.kind, Float(columns - spare + i) + gap, 1, text: cell.text)
			keys[keys.count - 1].label = cell.label
		}
		for (i, digit) in Board.signRows[0].enumerated() {
			let isLeft = i < Board.hand
			let x = isLeft ? Float(i) * left : Float(Board.hand) * left + gap + Float(i - Board.hand) * right
			put(.text, x, isLeft ? left : right, text: digit)
		}
		height += 1
	}

	/// Puts the row of digits under all the others, so that the letters come up to the thumbs. Where some columns stand
	/// lower than others, the digits keep their steps there, and the keyboard is that much higher.
	public mutating func sinkDigits() {
		func isFirst(_ key: Key) -> Bool { key.y + key.height / 2 < 1 }
		guard keys.contains(where: { isFirst($0) && ($0.code == Board.digits[5] || $0.text == Board.signRows[0][4]) }) else { return }
		let rise = keys.filter { !isFirst($0) }.map(\.y).reduce(height, min)
		let low = keys.filter(isFirst).map { $0.y + $0.height }.reduce(0, max)
		let under = height - rise
		for i in keys.indices { keys[i].y += isFirst(keys[i]) ? under : -rise }
		height = under + low
	}

	/// The lower row, its middle key where the user wants it.
	private mutating func putLower(
		_ left: [String], _ middle: String?, _ right: [String], _ shape: Shape, columns: Int, shift: Int, isAngled: Bool
	) {
		let extra = middle.map { [$0] } ?? []
		let hand = Float(Board.hand)
		if shape.gap > 0 {
			let isRight = shape.middle == .right
			fit(left + (isRight ? [] : extra), from: 0, hand)
			fit(right + (isRight ? extra : []), from: hand + shape.gap, Float(columns) - hand)
		} else if shape.middle == .inline, isAngled {
			let all = left + extra + right
			for (i, code) in all.enumerated() { putLetter(code, Float(columns - all.count) / 2 + Float(i), 1) }
		} else {
			for (i, code) in left.enumerated() { putLetter(code, Float(i), 1) }
			for (i, code) in right.enumerated() { putLetter(code, Float(Board.hand + shift + i), 1) }
			for code in extra { putLetter(code, Float(shape.middle == .center ? Board.hand : Board.core + shift), 1) }
		}
	}

	/// The lower row with the two keys of the last column in it.
	private mutating func putLower(
		_ left: [String], _ middle: String?, _ right: [String], _ edges: [String?], _ shape: Shape, columns: Int
	) {
		let isInside = shape.middle == .inline || shape.middle == .center
		let isSwapped = [.thirdSwapped, .leftSwapped, .sidesSwapped].contains(shape.last)
		let first = isSwapped ? edges[0] : edges[1]
		let second = isSwapped ? edges[1] : edges[0]
		let inside = middle.map { [$0] } ?? []
		var start = left + (isInside ? inside : [])
		var end = right + (isInside ? [] : inside)
		switch shape.last {
		case .left, .leftSwapped: start = [first, second].compactMap { $0 } + start
		case .sides, .sidesSwapped:
			start = [first].compactMap { $0 } + start
			end += [second].compactMap { $0 }
		default: end += [first, second].compactMap { $0 }
		}
		let hand = Float(Board.hand)
		if shape.gap > 0 {
			fit(start, from: 0, hand)
			fit(end, from: hand + shape.gap, Float(columns) - hand)
		} else {
			fit(start + end, from: 0, Float(columns), isCentered: true)
		}
	}

	/// Lays keys in a width, narrower when they are too many, from its left edge or centered.
	private mutating func fit(_ codes: [String], from: Float, _ width: Float, isCentered: Bool = false) {
		let unit = min(1, width / Float(max(1, codes.count)))
		let start = from + (isCentered ? (width - unit * Float(codes.count)) / 2 : 0)
		for (i, code) in codes.enumerated() { putLetter(code, start + Float(i) * unit, unit) }
	}

	// ======= Computer keyboards =======

	/// A whole ISO or ANSI keyboard, cut in two halves when there is a gap.
	public static func full(_ layout: Layout, _ shape: Shape, isAnsi: Bool) -> Board {
		var board = Board()
		let gap = shape.gap
		let isHidden = shape.last != .show
		let end: Float = 15
		func row(_ codes: [String], from: Float, cut: Int, isHidden: Bool = false) -> Float {
			var x = from
			for (i, code) in codes.enumerated() {
				if i == cut { x += gap }
				if !isHidden || i < 11 { board.putLetter(code, x, 1) }
				x += 1
			}
			return x
		}
		func tallEnter(_ x: Float, _ width: Float) {
			board.put(.enter, x + gap, width)
			board.keys[board.keys.count - 1].height = 2
		}
		if shape.hasDigits {
			board.put(.back, row(digits, from: 0, cut: 6), 2)
			board.height += 1
		}
		board.put(.tab, 0, 1.5)
		_ = row(upper, from: 1.5, cut: hand, isHidden: isHidden)
		let edge: Float = isHidden ? 12.5 : 13.5
		if isAnsi, shape.hasDigits, !isHidden {
			board.putLetter("Backslash", 13.5 + gap, 1.5)
		} else if isAnsi || !shape.hasDigits {
			board.put(.back, edge + gap, end - edge)
		} else {
			tallEnter(isHidden ? 12.75 : 13.75, isHidden ? 2.25 : 1.25)
		}
		board.height += 1
		board.put(.caps, 0, 1.75)
		let x = row(isAnsi ? Array(home[..<11]) : home, from: 1.75, cut: hand, isHidden: isHidden)
		if isAnsi {
			board.put(.enter, x, 2.25)
		} else if !shape.hasDigits {
			board.put(.enter, isHidden ? x - 1 : x, isHidden ? 2.25 : 1.25)
		}
		board.height += 1
		let shiftWidth: Float = isAnsi ? 2.25 : 1.25
		board.put(.shift, 0, shiftWidth)
		board.put(.shift, row(isAnsi ? Array(lower.dropFirst()) : lower, from: shiftWidth, cut: isAnsi ? 5 : 6), 2.75)
		board.height += 1
		board.putExtra(layout, isWhole: true, isLastHidden: isHidden)
		board.putThumbs(ThumbRow(shape.row), layout, shape, leftWidth: 7.25, rightWidth: 7.75)
		return board
	}

	/// A column keyboard, its thumb keys left out since the user's row replaces them. The two
	/// halves stand `gap` units apart whatever the real keyboard leaves between them.
	public static func columns(_ layout: Layout, _ drawn: [Column], _ shape: Shape) -> Board {
		var board = Board()
		let numbers = Set(digits)
		let hasOwnDigits = drawn.contains { $0.code.hasPrefix("Digit") }
		let middle = drawn.filter { $0.code == "KeyT" || $0.code == "KeyY" }.reduce(0) { $0 + $1.x / 2 }
		var used: [Column] = []
		for key in drawn {
			if hasOwnDigits, numbers.contains(key.code), key.row < 2, !shape.hasDigits { continue }
			let isLetter = function(key.code) == nil
			if isLetter, !layout.has(key.code) { continue }
			// Where a layout uses an outer key, it replaces the Shift drawn at its place.
			if let same = used.firstIndex(where: { $0.x == key.x && $0.y == key.y }) {
				if isLetter { used[same] = key }
			} else {
				used.append(key)
			}
		}
		let left = used.map(\.x).min() ?? 0
		let top = used.map(\.y).min() ?? 0
		let end = used.filter { $0.x < middle }.map { $0.x + 1 }.max() ?? left
		let start = used.filter { $0.x >= middle }.map(\.x).min() ?? end
		let half = end - left
		if shape.hasDigits, !hasOwnDigits {
			for (i, digit) in signRows[0].enumerated() {
				let x = Float(i % hand) * half / 5 + (i < hand ? 0 : half + shape.gap)
				board.put(.text, x, half / 5, text: digit)
			}
			board.height += 1
		}
		let first = board.height
		let isAngled = layout.isWanted(lower[0])
		for key in used {
			// The letters of a layout that types the lower row one key to the left keep their fingers.
			let place = lower.firstIndex(of: key.code) ?? 0
			let code = isAngled && (1..<6).contains(place) ? lower[place - 1] : key.code
			let kind = function(key.code)
			let x = key.x - left - (key.x < middle ? 0 : start - end - shape.gap)
			board.put(kind ?? .character, x, 1, code: kind == nil ? code : nil)
			board.keys[board.keys.count - 1].y = key.y - top + first
		}
		board.height = first + (used.map { $0.y + 1 }.max() ?? top) - top
		board.putExtra(layout, isWhole: true, isLastHidden: shape.last != .show)
		board.putThumbs(
			ThumbRow(shape.row), layout, shape, leftWidth: half, rightWidth: board.width - half - shape.gap)
		return board
	}

	private static func function(_ code: String) -> KeyKind? {
		if code.hasPrefix("Shift") { return .shift }
		return ["Tab": .tab, "CapsLock": .star, "Enter": .enter, "Backspace": .back][code]
	}

	// ======= Other pages =======

	/// The page of digits and signs.
	public static func signs() -> Board {
		var board = Board()
		for row in signRows {
			let unit = signWidth / Float(row.count)
			for (i, sign) in row.enumerated() { board.put(.text, Float(i) * unit, unit, text: sign) }
			board.height += 1
		}
		board.putPart(ThumbRow(signsRow).parts[0], from: 0, signWidth, isEven: true, isCentered: true)
		board.height += 1
		return board
	}

	/// Puts the keys that a field asks for at both sides of Space, or of the two that a split keyboard has.
	/// - Parameter first: What the one at the left writes.
	mutating func putFieldKeys(_ first: String) {
		let spaces = keys.indices.filter { keys[$0].kind == .space && keys[$0].width >= FieldKeys.least }.sorted { keys[$0].x < keys[$1].x }
		guard let left = spaces.first, let right = spaces.last else { return }
		let before = min(FieldKeys.width, keys[left].width * FieldKeys.share)
		let after = min(FieldKeys.width, keys[right].width * FieldKeys.share)
		func beside(_ space: Key, _ text: String, x: Float, width: Float) -> Key {
			var key = Key(kind: .text, code: nil, text: text, x: x, y: space.y, width: width)
			key.height = space.height
			return key
		}
		let start = beside(keys[left], first, x: keys[left].x, width: before)
		keys[left].x += before
		keys[left].width -= before
		keys[right].width -= after
		keys += [start, beside(keys[right], FieldKeys.end, x: keys[right].x + keys[right].width, width: after)]
	}

	/// What stands beside the digits of a field of numbers: the tools at one side, what erases at the other.
	public enum PadSides: String, CaseIterable, Sendable {
		case left, right, none
	}

	/// How the keys of a field of numbers stand.
	public struct Pad: Sendable {
		/// What the field takes besides digits, for instance a decimal comma.
		public var sign: String?
		/// Whether 7 8 9 stand at the top.
		public var isCalculator = false
		public var sides = PadSides.left
		public var needsGlobe = false

		public init() {}
	}

	/// The width of a digit, for one of a key beside it.
	private static let padDigit = Float(Tuning.Board.padDigit)
	/// The tools from top to bottom. iOS lets no keyboard select everything, which Android puts there.
	private static let padTools: [KeyKind] = [.page, .clips, .paste, .undo]

	/// The keys of a field that takes numbers only.
	public static func numberPad(_ pad: Pad) -> Board {
		var board = Board()
		let hasTools = pad.sides != .none
		let isSwapped = pad.sides == .right
		let from: Float = hasTools ? 1 : 0
		let end = from + 3 * padDigit
		if hasTools {
			for (row, kind) in padTools.enumerated() { board.putPad(kind, isSwapped ? end : 0, Float(row), 1) }
		}
		for row in 0..<3 {
			let first = 3 * (pad.isCalculator ? 2 - row : row) + 1
			for column in 0..<3 { board.putPad(.text, from + Float(column) * padDigit, Float(row), padDigit, text: String(first + column)) }
		}
		board.putPad(.text, from + padDigit, 3, padDigit, text: "0")
		// The two corners beside 0: the sign and the key that Apple requires, then what helps most.
		var corners: [KeyKind] = hasTools ? [.left, .right] : [.page, .paste]
		if pad.needsGlobe { corners[pad.sign == nil ? 0 : 1] = .globe }
		if let sign = pad.sign { board.putPad(.text, from, 3, padDigit, text: sign) } else { board.putPad(corners[0], from, 3, padDigit) }
		board.putPad(corners[1], from + 2 * padDigit, 3, padDigit)
		for (row, kind) in [KeyKind.back, .enter].enumerated() { board.putPad(kind, isSwapped ? 0 : end, Float(2 * row), 1, height: 2) }
		board.height = 4
		return board
	}

	private mutating func putPad(_ kind: KeyKind, _ x: Float, _ y: Float, _ width: Float, height: Float = 1, text: String? = nil) {
		put(kind, x, width, text: text)
		keys[keys.count - 1].y = y
		keys[keys.count - 1].height = height
	}

	// ======= Between the hands =======

	/// A row of the keys between the hands: « * » and a number make it higher or lower than a key, « - » leaves it free.
	private struct CenterRow {
		private static let free = "-"
		private static let heights: ClosedRange<Float> = 0.5...3

		let cells: [ThumbRow.Cell]
		let height: Float

		init(_ text: Substring) {
			let sides = text.split(separator: "*", maxSplits: 1)
			height = sides.count > 1 ? min(max(Float(sides[1]) ?? 1, CenterRow.heights.lowerBound), CenterRow.heights.upperBound) : 1
			cells = sides[0] == CenterRow.free ? [] : Array(ThumbRow(String(sides[0])).parts.joined())
		}

		var width: Float { cells.reduce(0) { $0 + $1.width } }
	}

	private static func centerRows(_ text: String) -> [CenterRow] { text.split(separator: "/").map(CenterRow.init) }

	/// The width of the keys between the hands, in key units; 0 without any.
	static func centerWidth(_ text: String) -> Float { centerRows(text).map(\.width).max() ?? 0 }

	/// The least width between the hands worth a key.
	private static let leastCenter = Float(Tuning.Board.leastCenter)

	/// Puts the user's keys between the hands, each row in the middle of the space its neighbors leave.
	private mutating func putCenter(_ text: String, margin: Float) {
		var rows = Board.centerRows(text)
		// Free rows at the top give way first, so that the others keep their place beside the letters.
		while let first = rows.first, first.cells.isEmpty, rows.reduce(0, { $0 + $1.height }) > height + 0.01 { rows.removeFirst() }
		let scale = min(1, height / max(1, rows.reduce(0) { $0 + $1.height }))
		let hands = keys
		var y: Float = 0
		for row in rows {
			let high = row.height * scale
			let free = Board.widestSpace(hands, y, y + high)
			let room = free.upperBound - free.lowerBound - 2 * margin
			if room >= Board.leastCenter, !row.cells.isEmpty {
				let unit = min(1, room / row.width)
				var x = free.lowerBound + margin + (room - unit * row.width) / 2
				for cell in row.cells {
					put(cell, x: x, y: y, width: cell.width * unit, height: high)
					x += cell.width * unit
				}
			}
			y += high
		}
	}

	/// The widest space without a key between two heights.
	private static func widestSpace(_ keys: [Key], _ top: Float, _ bottom: Float) -> Range<Float> {
		let row = keys.filter { $0.y < bottom - 0.01 && $0.y + $0.height > top + 0.01 }.sorted { $0.x < $1.x }
		var best: Range<Float> = 0..<0
		// Nothing is free before the first key.
		var end = Float.infinity
		for key in row {
			if key.x - end > best.upperBound - best.lowerBound { best = end..<key.x }
			end = max(end.isFinite ? end : 0, key.x + key.width)
		}
		return best
	}

	private mutating func put(_ cell: ThumbRow.Cell, x: Float, y: Float, width: Float, height: Float) {
		let kinds: [KeyKind] = cell.isPair ? [.up, .down] : [cell.kind]
		for (i, kind) in kinds.enumerated() {
			var key = Key(kind: kind, code: nil, text: cell.text, x: x, y: y, width: width)
			key.height = height / Float(kinds.count)
			key.y += Float(i) * key.height
			key.label = cell.label
			keys.append(key)
		}
	}

	// ======= Last rows =======

	/// The letters whose key the drawn keyboard lacks, in the order of a computer keyboard: under the thumbs of a split one, or
	/// beyond its columns.
	private mutating func putExtra(_ layout: Layout, isWhole: Bool, isLastHidden: Bool) {
		var known = Set(keys.compactMap(\.code)).union(["Space"])
		if !isWhole { for row in [Board.digits, Board.upper, Board.home, Board.lower] { known.formUnion(row) } }
		if isLastHidden { known.formUnion([Board.upper[11], Board.home[11]]) }
		let order = Board.rows.flatMap { $0 }
		let left = layout.rows.keys.filter { !known.contains($0) && layout.isWanted($0) }
			.sorted { (order.firstIndex(of: $0) ?? order.count, $0) < (order.firstIndex(of: $1) ?? order.count, $1) }
		if left.isEmpty { return }
		let unit = min(Board.mostExtra, width / Float(left.count))
		let start = (width - unit * Float(left.count)) / 2
		for (i, code) in left.enumerated() { putLetter(code, start + Float(i) * unit, unit) }
		height += 1
	}

	/// The user's row, kept usable: ★ and Enter are always somewhere, digits stay in reach when
	/// their row is hidden, and a layout without AltGr gets the page of signs.
	private func completed(_ row: ThumbRow, _ layout: Layout, _ shape: Shape) -> [[ThumbRow.Cell]] {
		var parts = row.parts
		var hasPage = row.has(.page)
		if !layout.hasAltgr {
			for part in parts.indices {
				for i in parts[part].indices where parts[part][i].kind == .alt {
					parts[part][i].kind = hasPage ? .tab : .page
					hasPage = true
				}
			}
		}
		if parts.allSatisfy(\.isEmpty) { parts = [[.init(kind: .space, width: 4), .init(kind: .back, width: 1)]] }
		func has(_ kind: KeyKind) -> Bool { parts.joined().contains { $0.kind == kind } || keys.contains { $0.kind == kind } }
		if !has(.star) { parts[0].insert(.init(kind: .star, width: 1.2), at: min(1, parts[0].count)) }
		let center = shape.gap > 0 ? Board.centerRows(shape.center).flatMap(\.cells) : []
		if !has(.back), !center.contains(where: { $0.kind == .back }) {
			let last = parts.count - 1
			let place = parts[last].lastIndex { $0.kind == .enter } ?? parts[last].count
			parts[last].insert(.init(kind: .back, width: 1), at: place)
		}
		if !has(.enter) { parts[parts.count - 1].append(.init(kind: .enter, width: 1.4)) }
		if !shape.hasDigits, !hasPage { parts[0].insert(.init(kind: .page, width: 1.2), at: 0) }
		if shape.needsGlobe, !has(.globe) { parts[0].insert(.init(kind: .globe, width: 1.1), at: 0) }
		return parts.filter { !$0.isEmpty }
	}

	private mutating func putThumbs(
		_ row: ThumbRow, _ layout: Layout, _ shape: Shape, leftWidth: Float, rightWidth: Float
	) {
		let parts = completed(row, layout, shape)
		if shape.gap > 0, parts.count == 2 {
			putPart(parts[0], from: 0, leftWidth, isEven: row.isEven, isCentered: false)
			putPart(parts[1], from: leftWidth + shape.gap, rightWidth, isEven: row.isEven, isCentered: false)
		} else {
			putPart(Array(parts.joined()), from: 0, width, isEven: row.isEven, isCentered: true)
		}
		height += 1
		if shape.gap > 0 { putCenter(shape.center, margin: shape.centerMargin) }
	}

	/// Shares a width between keys, by the width of each or evenly around Space.
	private mutating func putPart(
		_ cells: [ThumbRow.Cell], from: Float, _ width: Float, isEven: Bool, isCentered: Bool
	) {
		let widths = isEven ? Board.evenWidths(cells, width, isCentered) : Board.ownWidths(cells, width)
		var x = from
		for (cell, width) in zip(cells, widths) {
			put(cell, x: x, y: height, width: width, height: 1)
			x += width
		}
		// Not the end of the last key: the sum of the widths rounds.
		self.width = max(self.width, from + width)
	}

	private static func ownWidths(_ cells: [ThumbRow.Cell], _ width: Float) -> [Float] {
		let sum = cells.reduce(0) { $0 + $1.width }
		return cells.map { $0.width * width / sum }
	}

	private static func evenWidths(_ cells: [ThumbRow.Cell], _ width: Float, _ isCentered: Bool) -> [Float] {
		let spaces = Float(cells.filter { $0.kind == .space }.count)
		let others = Float(cells.count) - spaces
		if spaces == 0 { return cells.map { _ in width / others } }
		let before = Float(cells.prefix { $0.kind != .space }.count)
		let after = others - before
		// Space stands in the middle: the side with fewer keys then has wider ones.
		let isMiddle = isCentered && spaces == 1 && before > 0 && after > 0
		let most = isMiddle ? 2 * max(before, after) : others
		let same = min(mostSame, width / (most + leastSpace * spaces))
		if !isMiddle { return cells.map { $0.kind == .space ? (width - others * same) / spaces : same } }
		let side = most / 2 * same
		return cells.enumerated().map { i, cell in
			cell.kind == .space ? width - 2 * side : side / (Float(i) < before ? before : after)
		}
	}
}
