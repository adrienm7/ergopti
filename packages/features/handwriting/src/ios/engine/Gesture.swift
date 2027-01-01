// packages/features/handwriting/src/ios/engine/Gesture.swift

/// What a stroke orders instead of writing. Each has a shape that no letter has at that size, so that a sign is never
/// taken for an order: all but the first are read only when the stroke is alone on the area. The figures of Gesture.java.
public enum Gesture: String, Sendable {
	case none
	/// A line that goes back and forth over what it strikes out.
	case erase
	/// A wide arch open to the top, « ‿ »: the next word follows the last without a space.
	case join
	/// A long flat line to the right: a space.
	case space
	/// Down, then left, as the arrow of the Enter key.
	case enter

	/// How many times a line that strikes out goes across, and how much of its width each time takes.
	private static let legs = Figures.Gesture.legs
	private static let leg = Figures.Gesture.leg
	/// The least width of each, in widths of the area; and of what strikes out, in its own heights.
	private static let erased = Figures.Gesture.erased
	private static let arch = Figures.Gesture.arch
	private static let line = Figures.Gesture.line
	private static let turned = Figures.Gesture.turned
	private static let flatErased = Figures.Gesture.flatErased
	/// How much longer than its two ends a straight line may be, and how much a flat one may rise.
	private static let straight = Figures.Gesture.straight
	private static let rise = Figures.Gesture.rise
	/// The arch: how deep it is in its widths, how uneven its ends are in its heights, and where its bottom is.
	private static let shallow = Figures.Gesture.shallow
	private static let deep = Figures.Gesture.deep
	private static let uneven = Figures.Gesture.uneven
	private static let middle = Figures.Gesture.middle
	private static let back = Figures.Gesture.back
	/// The arrow: how far each part leans, how high it is in heights of the area, and how wide in its own heights.
	private static let leans = Figures.Gesture.leans
	private static let high = Figures.Gesture.high
	private static let wide = Figures.Gesture.wide

	/// - Parameters:
	///   - width: The width of the area, in the unit of the ink.
	///   - height: Its height.
	public init(_ stroke: Ink.Stroke, width: Double, height: Double) {
		let points = stroke.points.map { (x: Double($0.x), y: Double($0.y)) }
		let first = points[0]
		let last = points[points.count - 1]
		let xs = points.map(\.x)
		let left = xs.min()!
		let right = xs.max()!
		let top = points.map(\.y).min()!
		let lowest = points.max { $0.y < $1.y }!
		let w = right - left
		let h = lowest.y - top
		if w >= Gesture.erased * width, w >= Gesture.flatErased * h,
			Gesture.crossings(xs, Gesture.leg * w) >= Gesture.legs
		{
			self = .erase
			return
		}
		let goesOn = Gesture.goesOn(xs, Gesture.back * w)
		if w >= Gesture.line * width, h <= Gesture.rise * w, goesOn,
			Gesture.length(points[0...]) <= Gesture.straight * w
		{
			self = .space
			return
		}
		if w >= Gesture.arch * width, goesOn, h >= Gesture.shallow * w, h <= Gesture.deep * w,
			max(first.y, last.y) - top <= Gesture.uneven * h,
			lowest.x - left >= Gesture.middle * w, right - lowest.x >= Gesture.middle * w
		{
			self = .join
			return
		}
		let isLarge = w >= Gesture.turned * width && w >= Gesture.wide * h && h >= Gesture.high * height
		self = isLarge && Gesture.turns(points) ? .enter : .none
	}

	/// How many times it goes across, each at least this far.
	private static func crossings(_ xs: [Double], _ least: Double) -> Int {
		var count = 0
		var way = 0.0
		var end = xs[0]
		for x in xs.dropFirst() {
			let by = x - end
			if way != 0, by * way > 0 {
				end = x
			} else if abs(by) >= least {
				way = by > 0 ? 1 : -1
				end = x
				count += 1
			}
		}
		return count
	}

	/// Whether it only goes to the right.
	private static func goesOn(_ xs: [Double], _ least: Double) -> Bool {
		var far = xs[0]
		for x in xs {
			if x < far - least { return false }
			far = max(far, x)
		}
		return true
	}

	/// Whether it goes straight down, then straight to the left.
	private static func turns(_ points: [(x: Double, y: Double)]) -> Bool {
		let first = points[0]
		let last = points[points.count - 1]
		var corner = 0
		var most = 0.0
		for (i, point) in points.enumerated() {
			let far = abs((last.x - first.x) * (point.y - first.y) - (last.y - first.y) * (point.x - first.x))
			if far > most {
				most = far
				corner = i
			}
		}
		if corner == 0 { return false }
		let down = points[corner].y - first.y
		let back = points[corner].x - last.x
		return down > 0 && back > 0
			&& abs(points[corner].x - first.x) <= leans * down
			&& abs(last.y - points[corner].y) <= leans * back
			&& isStraight(points[...corner]) && isStraight(points[corner...])
	}

	private static func isStraight(_ part: ArraySlice<(x: Double, y: Double)>) -> Bool {
		length(part) <= straight * distance(part[part.startIndex], part[part.endIndex - 1])
	}

	private static func length(_ part: ArraySlice<(x: Double, y: Double)>) -> Double {
		zip(part, part.dropFirst()).reduce(0) { $0 + distance($1.0, $1.1) }
	}

	private static func distance(_ a: (x: Double, y: Double), _ b: (x: Double, y: Double)) -> Double {
		let x = b.x - a.x
		let y = b.y - a.y
		return (x * x + y * y).squareRoot()
	}
}
