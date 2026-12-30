// apps/ergoptia/src/ios/src/core/KeyOutline.swift

/// How a key that writes is drawn.
public enum KeyLook: String, CaseIterable, Sendable {
	case relief, swell, flat, outline, bare
}

/// The outline of a key, as the Android keyboard draws it. Only its drawing changes: the area a finger touches stays the
/// whole key.
public enum KeyOutline: String, CaseIterable, Sendable {
	case round, squircle, arch, leaf, cut

	/// One part of an outline, which begins where the one before ends.
	public enum Step: Equatable, Sendable {
		case line(to: SIMD2<Double>)
		case curve(to: SIMD2<Double>, SIMD2<Double>, SIMD2<Double>)
	}

	/// How far the curve of a squircle reaches along each side, for each unit of its corner.
	private static let reach = Tuning.Shape.reach
	/// The share of a side past which its curve stays near the corner of the key.
	private static let tight = Tuning.Shape.tight
	/// The share of the height that the wide corners of a leaf and of an arch take, whatever the setting of the corners.
	private static let wide = Tuning.Shape.wide
	/// Where the handles of a curve stand to draw a quarter of a circle, from its corner, for each unit of its radius.
	private static let circle = Tuning.Shape.circle

	/// The outline of a key of this size, from the point where it starts, all around it.
	/// - Parameter corner: How round the settings want it.
	public func steps(width: Double, height: Double, corner: Double) -> (start: SIMD2<Double>, steps: [Step]) {
		let high = min(width, height)
		let round = max(0, min(corner, high / 2))
		let wide = max(round, high * KeyOutline.wide)
		// From the left of the top, clockwise.
		let reaches: [Double]
		switch self {
		case .round, .cut: reaches = [round, round, round, round]
		case .squircle: reaches = Array(repeating: min(high / 2, round * KeyOutline.reach), count: 4)
		case .leaf: reaches = [wide, round / 2, wide, round / 2]
		case .arch: reaches = [wide, wide, round / 2, round / 2]
		}
		let corners = [SIMD2(0, 0), SIMD2(width, 0), SIMD2(width, height), SIMD2(0, height)]
		/// The way along each side that ends at the corner of its number.
		let sides = [SIMD2(0.0, -1.0), SIMD2(1, 0), SIMD2(0, 1), SIMD2(-1, 0)]
		let bend = self == .squircle ? KeyOutline.tight : KeyOutline.circle
		var steps: [Step] = []
		for i in [1, 2, 3, 0] {
			let (corner, reach) = (corners[i], reaches[i])
			let (from, to) = (corner - sides[i] * reach, corner + sides[(i + 1) % 4] * reach)
			steps.append(.line(to: from))
			if self == .cut { steps.append(.line(to: to)) } else {
				steps.append(.curve(to: to, corner - sides[i] * reach * bend, corner + sides[(i + 1) % 4] * reach * bend))
			}
		}
		return (SIMD2(reaches[0], 0), steps)
	}
}
