// packages/features/handwriting/src/ios/engine/Ink.swift

/// What a pen or a finger wrote: strokes in the order they were drawn, each with its points. The lengths
/// are in one unit of the caller's choice, x to the right and y downwards.
public struct Ink: Sendable {
	public struct Point: Sendable {
		public let x: Float
		public let y: Float

		public init(x: Float, y: Float) {
			self.x = x
			self.y = y
		}
	}

	/// One line, from where the pen touched to where it left.
	public struct Stroke: Sendable {
		/// Whether a pen drew it, not a finger.
		public let pen: Bool
		public private(set) var points: [Point]

		/// - Parameter first: Where the pen touched: a stroke is never empty.
		public init(pen: Bool, first: Point) {
			self.pen = pen
			points = [first]
			points.reserveCapacity(Figures.Ink.room)
		}

		public mutating func add(_ point: Point) { points.append(point) }
	}

	public var strokes: [Stroke]

	public init(strokes: [Stroke] = []) { self.strokes = strokes }
}
