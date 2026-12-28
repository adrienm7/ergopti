// packages/features/dictionary/src/ios/engine/KeyNeighbours.swift

/// Where the letters are on the keyboard in use, whatever its layout and shape:
/// which are beside each other, which are beside the space bar, and how far a
/// touch fell from each. Never changes: the app makes another when the layout
/// or its shape does.
public struct KeyNeighbours: Sendable {
	/// A key as drawn, in widths of a usual key.
	public struct Key: Sendable {
		let letter: UInt16
		let left: Float
		let top: Float
		let width: Float
		let height: Float
		/// Where the finger falls when it means this key: its middle, unless the habit of the user is known.
		private(set) var aimX: Float
		private(set) var aimY: Float
		/// What it types besides with Shift, such as « ; » on the key of « , ».
		private(set) var others: Units = []

		/// - Parameter letter: The lower-case letter it types without a modifier, or a space.
		public init(letter: UInt16, left: Float, top: Float, width: Float, height: Float) {
			self.letter = letter
			self.left = left
			self.top = top
			self.width = width
			self.height = height
			aimX = left + width / 2
			aimY = top + height / 2
		}

		/// The same key for a user whose fingers fall beside its middle: a touch is then measured from there. The key
		/// itself, and so its neighbors, stay where they are.
		public func aimed(right: Float, below: Float) -> Key {
			var key = self
			key.aimX += right
			key.aimY += below
			return key
		}

		/// The same key when it types other characters too: a finger that misses a letter for it writes one of them.
		public func typing(_ shifted: Units) -> Key {
			var key = self
			key.others = shifted
			return key
		}

		/// Whether another key is close enough for a finger to miss one for the other.
		func touches(_ other: Key) -> Bool {
			let slackX = min(width, other.width) * KeyNeighbours.slack
			let slackY = min(height, other.height) * KeyNeighbours.slack
			let overX = min(left + width, other.left + other.width) - max(left, other.left)
			let overY = min(top + height, other.top + other.height) - max(top, other.top)
			return overX > -slackX && overY > -slackY && (overX > slackX || overY > slackY)
		}
	}

	/// The share of a key its edge may be away from another, or must overlap it by.
	private static let slack: Float = 0.25
	private static let space: UInt16 = 0x20
	/// How far from the edge of the space bar a finger that misses it falls, in key widths.
	private static let near: Float = 0.4

	/// What the keys beside each one type alone, but for the space bar, in the order they are drawn.
	private var beside: [UInt16: Units] = [:]
	/// The character a key types alone, for each one it types with Shift.
	private var alone: [UInt16: UInt16] = [:]
	private static let straightApostrophe: UInt16 = 0x27
	private var keys: [UInt16: Key] = [:]

	public init(_ drawn: [Key]) {
		for (i, a) in drawn.enumerated() {
			keys[a.letter] = a
			// The keyboard may write the typographic one for this key.
			if a.letter == KeyNeighbours.straightApostrophe { alone[Letters.apostrophe] = a.letter }
			for other in a.others { alone[other] = a.letter }
			for (j, b) in drawn.enumerated() where i != j && b.letter != KeyNeighbours.space && a.touches(b) {
				beside[a.letter, default: []].append(b.letter)
			}
		}
	}

	/// Whether two lower-case letters are on keys that touch.
	public func touching(_ a: UInt16, _ b: UInt16) -> Bool {
		beside[a]?.contains(b) ?? false
	}

	/// What the key of a character types alone: « , » for « ; »; the character itself when no key types it with Shift.
	func plain(_ typed: UInt16) -> UInt16 { keys[typed] == nil ? alone[typed] ?? typed : typed }

	/// What the keys beside the one of a character type alone.
	func around(_ typed: UInt16) -> Units { beside[plain(typed)] ?? [] }

	/// Whether a lower-case letter is on a key beside the space bar.
	public func besideSpace(_ letter: UInt16) -> Bool {
		touching(KeyNeighbours.space, letter)
	}

	/// Whether a finger that fell here may have missed the space bar, whose middle tells nothing: it is long. Above it, the
	/// letters answer.
	func isBesideSpaceBar(_ x: Float, _ y: Float) -> Bool {
		guard let bar = keys[KeyNeighbours.space] else { return false }
		let near = KeyNeighbours.near
		return x > bar.left - near && x < bar.left + bar.width + near && y > bar.top && y < bar.top + bar.height + near
	}

	/// The square of the distance from a point to where a finger falls for a letter, or nil without such a key.
	public func square(from letter: UInt16, _ x: Float, _ y: Float) -> Float? {
		guard let key = keys[letter] else { return nil }
		let dx = x - key.aimX
		let dy = y - key.aimY
		return dx * dx + dy * dy
	}
}
