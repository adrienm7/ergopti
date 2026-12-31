// apps/ergoptia/src/ios/src/core/ThemeMaker.swift

/// Makes a theme from one color, which may be the one a photo shows most. In whole numbers, so that Android makes the same
/// one (theme_maker_vectors.json); the palette then moves what would not read.
public struct ThemeMaker: Equatable, Sendable {
	/// A color as red, green and blue, from 0 to 255.
	typealias Point = SIMD3<Int>

	private static let whole = 100
	/// A sixth of the turn of the hues, in as many steps as a channel has.
	private static let sixth = 256
	private static let turn = 6 * sixth
	private static let light = Point(299, 587, 114)

	let top, back, key, ink, accent: Point

	/// - Parameter isDeep: Whether the theme is dark.
	init(_ color: Point, isDeep: Bool) {
		let (black, white) = (Point.zero, Point(repeating: 255))
		let (far, near) = isDeep ? (black, white) : (white, black)
		func mixed(_ other: Point, _ percent: Int) -> Point {
			(color &* (ThemeMaker.whole - percent) &+ other &* percent &+ ThemeMaker.whole / 2) / ThemeMaker.whole
		}
		typealias Is = Tuning.Create
		top = mixed(far, isDeep ? Is.deepTop : Is.paleTop)
		back = mixed(far, isDeep ? Is.deepBack : Is.paleBack)
		key = mixed(far, isDeep ? Is.deepKey : Is.paleKey)
		ink = mixed(near, isDeep ? Is.deepInk : Is.paleInk)
		accent = mixed(near, isDeep ? Is.deepAccent : Is.paleAccent)
	}

	/// - Parameter hex: « #6cb6ff », as a setting holds it.
	public init?(hex: String, isDeep: Bool) {
		guard let point = ThemeMaker.point(hex) else { return nil }
		self.init(point, isDeep: isDeep)
	}

	static func point(_ hex: String) -> Point? {
		Int(hex.dropFirst(), radix: 16).map { Point($0 >> 16 & 255, $0 >> 8 & 255, $0 & 255) }
	}

	/// - Parameter pixels: Four bytes for each point: red, green, blue and one that says nothing.
	public init(pixels: [UInt8]) {
		self.init(
			photo: stride(from: 0, to: pixels.count, by: 4).map { Point(Int(pixels[$0]), Int(pixels[$0 + 1]), Int(pixels[$0 + 2])) })
	}

	/// The theme of a photo, from some of its points: dark when the photo is.
	init(photo points: [Point]) {
		self.init(ThemeMaker.main(points), isDeep: ThemeMaker.isDeep(ThemeMaker.mean(points)))
	}

	/// Whether a color asks for a dark theme.
	static func isDeep(_ color: Point) -> Bool { (color &* light).wrappedSum() / 1000 < Tuning.Create.darkUnder }

	static func mean(_ points: [Point]) -> Point { mean(points.reduce(.zero, &+), points.count) }

	private static func mean(_ sum: Point, _ count: Int) -> Point { (sum &+ count / 2) / count }

	/// The color a photo shows most: the mean of its liveliest hue, or that of all its points when it is gray.
	static func main(_ points: [Point]) -> Point {
		let hues = Tuning.Create.hues
		var (weights, sums) = ([Int](repeating: 0, count: hues), [Point](repeating: .zero, count: hues))
		for point in points {
			let (red, green, blue) = (point.x, point.y, point.z)
			let width = point.max() - point.min()
			if width == 0 { continue }
			let far: Int
			switch point.max() {
			case red: far = green - blue + (green < blue ? 6 * width : 0)
			case green: far = blue - red + 2 * width
			default: far = red - green + 4 * width
			}
			// Half a part further: the reds stand on both sides of 0, and are one hue.
			let hue = (far * sixth / width + turn / hues / 2) % turn * hues / turn
			weights[hue] += width
			sums[hue] = sums[hue] &+ point &* width
		}
		if weights.reduce(0, +) < Tuning.Create.gray * points.count { return mean(points) }
		let best = weights.firstIndex(of: weights.max()!)!
		return mean(sums[best], weights[best])
	}
}

extension Settings {
	/// Wears these colors, each of which may then be changed; what they do not say comes from them.
	public mutating func wear(_ made: ThemeMaker) {
		forgetOwnColors()
		restore("themeNight")
		for (id, color) in [("cTop", made.top), ("cBack", made.back), ("cKey", made.key), ("cText", made.ink), ("cHot", made.accent)] {
			self[id] = .text(Tone(red: Double(color.x) / 255, green: Double(color.y) / 255, blue: Double(color.z) / 255).hex)
		}
	}

	/// Makes the theme worn the user's own, drawing included.
	public mutating func ownTheme(isDark: Bool) {
		let palette = Palette(self, isDark: isDark, needsStrongEdge: false)
		let drawn = palette.scene.isEmpty ? "" : theme(isDark: isDark)
		forgetOwnColors()
		restore("themeNight")
		let colors = [
			("cTop", palette.top), ("cBack", palette.back), ("cKey", palette.key), ("cText", palette.ink), ("cHot", palette.accent),
			("cFn", palette.special), ("cEnter", palette.dress(.enter).fill)
		]
		for (id, color) in colors { self[id] = .text(color.hex) }
		self["ownScene"] = .text(drawn)
	}

	/// Wears the colors of the user's own, without those that would not come from the ones about to be set.
	mutating func forgetOwnColors() {
		self["theme"] = .text(Palette.Theme.custom.rawValue)
		for id in ["cFn", "cEnter", "ownScene"] { restore(id) }
	}
}
