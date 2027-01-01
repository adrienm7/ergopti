// packages/features/handwriting/src/ios/engine/Frames.swift

/// The ink as the network reads it: one frame for each step along the lines, and one for each move of the pen above the
/// page. The numbers of Frames.java and of the learning (train_handwriting.py), which say what each one is.
struct Frames {
	/// The step along a line, and the cells of the ink around, in heights of a small letter.
	private static let step = Figures.Frames.step
	private static let cellWide = Figures.Frames.cellWide
	private static let cellHigh = Figures.Frames.cellHigh
	private static let columns = Figures.Frames.columns
	private static let rows = Figures.Frames.rows
	private static let moves = Figures.Frames.moves
	static let numbers = moves + columns * rows
	/// How far the ink of a line usually strays from its middle, in heights of a small letter.
	private static let spread = Figures.Frames.spread
	/// A line this many times longer than its height is no letter.
	private static let longest = Figures.Frames.longest
	/// The points in a cell from which it is full, and the longest move of the pen above the page.
	private static let full = Float(Figures.Frames.full)
	private static let far = Double(Figures.Frames.far)

	private struct Place {
		var x: Double
		var y: Double
		let move: Bool
	}

	let count: Int
	/// Frame after frame.
	let values: [Float]
	/// Where each frame is, in the unit of the ink, and the height of a small letter.
	let xs: [Double]
	let unit: Double

	/// - Parameter least: The smallest height a small letter may have, in the unit of the ink.
	init(_ strokes: [Ink.Stroke], least: Double) {
		let (unit, middle) = Frames.measure(strokes, least)
		var places: [Place] = []
		var ends = Set<Int>()
		for stroke in strokes {
			let line = Frames.cut(stroke, unit)
			if let last = places.last {
				places.append(Place(x: (last.x + line[0].x) / 2, y: (last.y + line[0].y) / 2, move: true))
			}
			places += line
			ends.insert(places.count - 1)
		}
		var values = [Float](repeating: 0, count: places.count * Frames.numbers)
		for (i, place) in places.enumerated() {
			let at = i * Frames.numbers
			if place.move {
				values[at + 3] = Float(Frames.clip((places[i + 1].x - places[i - 1].x) / unit / Frames.far, 1))
				values[at + 4] = Float(Frames.clip((places[i + 1].y - places[i - 1].y) / unit / Frames.far, 1))
				values[at + 7] = 1
			} else {
				if i > 0, !places[i - 1].move {
					values[at] = Float((place.x - places[i - 1].x) / (Frames.step * unit))
					values[at + 1] = Float((place.y - places[i - 1].y) / (Frames.step * unit))
				} else {
					values[at + 5] = 1
				}
				values[at + 2] = Float(Frames.clip((place.y - middle) / unit / 2, 2))
				if ends.contains(i) { values[at + 6] = 1 }
			}
			Frames.around(places, i, unit, &values, at + Frames.moves)
		}
		self.unit = unit
		self.values = values
		count = places.count
		xs = places.map(\.x)
	}

	private static func clip(_ value: Double, _ most: Double) -> Double { max(-most, min(most, value)) }

	private static func length(_ x: Double, _ y: Double) -> Double { (x * x + y * y).squareRoot() }

	/// How much ink is in each cell around a frame.
	private static func around(_ places: [Place], _ i: Int, _ unit: Double, _ values: inout [Float], _ at: Int) {
		let here = places[i]
		for place in places where !place.move {
			let column = ((place.x - here.x) / (cellWide * unit) + Double(columns) / 2).rounded(.down)
			let row = ((place.y - here.y) / (cellHigh * unit) + Double(rows) / 2).rounded(.down)
			if column >= 0, column < Double(columns), row >= 0, row < Double(rows) {
				values[at + Int(row) * columns + Int(column)] += 1
			}
		}
		for k in at..<(at + columns * rows) { values[k] = min(values[k] / full, 1) }
	}

	/// The height of a small letter, from how far the ink strays from its middle; and that middle.
	private static func measure(_ strokes: [Ink.Stroke], _ least: Double) -> (Double, Double) {
		var (all, sum, squares, longest, tops) = (0.0, 0.0, 0.0, 0.0, 0.0)
		for stroke in strokes {
			let points = stroke.points
			var (left, right) = (Double(points[0].x), Double(points[0].x))
			var (top, bottom) = (Double(points[0].y), Double(points[0].y))
			tops += top
			for i in points.indices.dropFirst() {
				let (x, y) = (Double(points[i].x), Double(points[i].y))
				let w = length(x - Double(points[i - 1].x), y - Double(points[i - 1].y))
				let height = (y + Double(points[i - 1].y)) / 2
				all += w
				sum += w * height
				squares += w * height * height
				(left, right) = (min(left, x), max(right, x))
				(top, bottom) = (min(top, y), max(bottom, y))
			}
			longest = max(longest, length(right - left, bottom - top))
		}
		if all <= 0 { return (least, tops / Double(strokes.count)) }
		let middle = sum / all
		let strays = max(0, squares / all - middle * middle).squareRoot()
		return (max(strays / spread, Frames.longest * longest, least), middle)
	}

	/// The line with a point at each step.
	private static func cut(_ stroke: Ink.Stroke, _ unit: Double) -> [Place] {
		let points = stroke.points
		func place(_ i: Int) -> Place { Place(x: Double(points[i].x), y: Double(points[i].y), move: false) }
		let step = Frames.step * unit
		var lengths = [0.0]
		var all = 0.0
		for i in points.indices.dropFirst() {
			let (a, b) = (place(i - 1), place(i))
			lengths.append(length(b.x - a.x, b.y - a.y))
			all += lengths[i]
		}
		let steps = Int(all / step)
		var line = [place(0)]
		if steps < 1 {
			if all > step * 0.3 { line.append(place(points.count - 1)) }
			return line
		}
		var gone = 0.0
		var next = 1
		for i in points.indices.dropFirst() {
			let (a, b) = (place(i - 1), place(i))
			while next <= steps, lengths[i] > 0, gone + lengths[i] >= Double(next) * step {
				let t = (Double(next) * step - gone) / lengths[i]
				line.append(Place(x: a.x + t * (b.x - a.x), y: a.y + t * (b.y - a.y), move: false))
				next += 1
			}
			gone += lengths[i]
		}
		// A sum that falls short of the last step by a rounding.
		if all - Double(next - 1) * step > step / 2 { line.append(place(points.count - 1)) }
		return line
	}
}
