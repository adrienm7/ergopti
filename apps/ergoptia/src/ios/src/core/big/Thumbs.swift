// apps/ergoptia/src/ios/src/core/big/Thumbs.swift

/// Where each thumb goes for the sides of the big keys: a board under the left hand is as in a mirror, and learns apart.
public struct Thumbs: Codable, Sendable {
	private var left = ""
	private var right = ""
	private var turns = Turns()
	private var isLeft = false
	private var isMoved = false
	/// Whether they learned something since they were read.
	public var isChanged: Bool { isMoved || turns.isChanged }

	private enum CodingKeys: String, CodingKey {
		case left, right
	}

	public init() {}

	public init(from decoder: Decoder) throws {
		let box = try decoder.container(keyedBy: CodingKeys.self)
		left = try box.decode(String.self, forKey: .left)
		right = try box.decode(String.self, forKey: .right)
		turns = Turns(right)
	}

	public func encode(to encoder: Encoder) throws {
		var box = encoder.container(keyedBy: CodingKeys.self)
		try box.encode(isLeft ? turns.saved : left, forKey: .left)
		try box.encode(isLeft ? right : turns.saved, forKey: .right)
	}

	/// The turns of the hand that types, `isLeft` saying which.
	subscript(_ isLeft: Bool) -> Turns {
		get { isLeft == self.isLeft ? turns : Turns(isLeft ? left : right) }
		set {
			if isLeft != self.isLeft {
				isMoved = isChanged
				if self.isLeft { left = turns.saved } else { right = turns.saved }
				self.isLeft = isLeft
			}
			turns = newValue
		}
	}
}
