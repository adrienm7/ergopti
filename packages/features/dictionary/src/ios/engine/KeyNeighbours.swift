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

	private var beside: [UInt16: Set<UInt16>] = [:]
	private var keys: [UInt16: Key] = [:]

	public init(_ drawn: [Key]) {
		for (i, a) in drawn.enumerated() {
			keys[a.letter] = a
			for (j, b) in drawn.enumerated() where i != j && a.touches(b) {
				beside[a.letter, default: []].insert(b.letter)
			}
		}
	}

	/// Whether two lower-case letters are on keys that touch.
	public func touching(_ a: UInt16, _ b: UInt16) -> Bool {
		beside[a]?.contains(b) ?? false
	}

	/// Whether a lower-case letter is on a key beside the space bar.
	public func besideSpace(_ letter: UInt16) -> Bool {
		touching(KeyNeighbours.space, letter)
	}

	/// The square of the distance from a point to where a finger falls for a letter, or nil without such a key.
	public func square(from letter: UInt16, _ x: Float, _ y: Float) -> Float? {
		guard let key = keys[letter] else { return nil }
		let dx = x - key.aimX
		let dy = y - key.aimY
		return dx * dx + dy * dy
	}
}
