// apps/ergoptia/src/ios/src/core/Palette.swift

import Foundation

/// A color, and what derives others from it.
public struct Tone: Equatable, Sendable {
	public let red, green, blue: Double

	public static let white = Tone(red: 1, green: 1, blue: 1)
	public static let black = Tone(red: 0, green: 0, blue: 0)

	init(red: Double, green: Double, blue: Double) {
		self.red = red
		self.green = green
		self.blue = blue
	}

	/// - Parameter hex: « 6cb6ff ».
	public init?(hex: String) {
		guard hex.count == 6, let value = Int(hex, radix: 16) else { return nil }
		func part(_ shift: Int) -> Double { Double(value >> shift & 255) / 255 }
		self.init(red: part(16), green: part(8), blue: part(0))
	}

	/// - Parameter hue: In degrees.
	init(hue: Double, saturation: Double, value: Double) {
		func part(_ offset: Double) -> Double {
			let k = (offset + hue / 60).truncatingRemainder(dividingBy: 6)
			return value - value * saturation * max(0, min(k, 4 - k, 1))
		}
		self.init(red: part(5), green: part(3), blue: part(1))
	}

	private var parts: [Double] { [red, green, blue] }

	func mixed(with other: Tone, _ share: Double) -> Tone {
		func part(_ path: KeyPath<Tone, Double>) -> Double { self[keyPath: path] * (1 - share) + other[keyPath: path] * share }
		return Tone(red: part(\.red), green: part(\.green), blue: part(\.blue))
	}

	/// The relative luminance of WCAG.
	var luminance: Double {
		zip(parts, [0.2126, 0.7152, 0.0722]).reduce(0) { sum, part in
			let (value, weight) = part
			return sum + weight * (value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4))
		}
	}

	public func contrast(with other: Tone) -> Double {
		let (a, b) = (luminance, other.luminance)
		return (max(a, b) + 0.05) / (min(a, b) + 0.05)
	}

	/// The color itself, or its nearest shade that reaches this contrast.
	func readable(on ground: Tone, _ least: Double) -> Tone {
		let end = Tone.black.contrast(with: ground) >= Tone.white.contrast(with: ground) ? Tone.black : .white
		for step in 0..<Tone.steps {
			let tried = shaded(toward: end, Double(step) / Double(Tone.steps))
			if tried.contrast(with: ground) >= least { return tried }
		}
		return end
	}

	private static let steps = 25
	/// Under this saturation a color is a gray, which must not take a hue.
	private static let gray = 0.1

	/// A darker shade stays vivid, where black alone would turn orange into brown.
	private func shaded(toward end: Tone, _ share: Double) -> Tone {
		if end == .white { return mixed(with: end, share) }
		let high = parts.max()!
		let range = high - parts.min()!
		guard high > 0, range / high > Tone.gray else { return mixed(with: end, share) }
		let hue: Double
		if high == red { hue = (green - blue) / range } else if high == green { hue = 2 + (blue - red) / range } else {
			hue = 4 + (red - green) / range
		}
		return Tone(
			hue: (hue * 60 + 360).truncatingRemainder(dividingBy: 360), saturation: min(1, range / high + share),
			value: high * (1 - share))
	}
}

/// Every color of the keyboard, made from two: an accent and a neutral. The
/// others are lighter or darker shades of them, and each text color is moved
/// until it reads well on what it stands on. No other file holds a color.
public struct Palette: Sendable {
	/// The themes, the first one until the user chooses.
	public enum Theme: String, CaseIterable, Sendable {
		case petrol, blue, violet, rose, red, amber, green, light, dark, system
	}

	/// How the keys that are no letter are dressed.
	public enum Style: String, CaseIterable, Sendable {
		case glow, quiet, gradient, floating, plain
	}

	/// The colors and the shape of one key.
	public struct Dress: Sendable {
		public let fill: Tone
		public let ink: Tone
		public var isPill = false
		/// Drawn as its sign alone.
		public var isBare = false
	}

	/// Contrast of WCAG AAA for text, and what a small sign or a shape needs.
	public static let textContrast = 7.0
	public static let signContrast = 4.5
	private static let deepContrast = 5.5
	private static let usualAccent = Tone(hex: "6cb6ff")!
	private static let neutral = Tone(hex: "14171a")!
	/// The themes of one hue: that of the keys, then that of the accent, in degrees.
	private static let hues: [Theme: (keys: Double, accent: Double)] = [
		.petrol: (187, 208), .blue: (218, 208), .violet: (265, 265), .rose: (325, 325), .red: (355, 355), .amber: (32, 38),
		.green: (150, 150)
	]
	/// How dark the keys that write nothing are, on a dark background and on a light one.
	private static let belowDark = 0.55
	private static let belowLight = 0.16
	private static let commandShare = 0.75
	/// From this luminance a background counts as light.
	private static let lightFrom = 0.18

	public let back, key, special, ink, dim, pressed, accent, mark: Tone
	private let accentInk, deep, vivid, pale, paleInk, enter: Tone
	private let style: Style

	/// - Parameters:
	///   - accent: The user's own accent, or nil for that of the theme.
	///   - isDark: Whether the system is in its dark look, for the theme that follows it.
	public init(_ theme: Theme, _ style: Style, accent own: Tone? = nil, isDark: Bool) {
		self.style = style
		let neutral = Palette.neutral
		if let hue = Palette.hues[theme] {
			accent = own ?? Tone(hue: hue.accent, saturation: 0.55, value: 1)
			back = Tone(hue: hue.keys, saturation: 0.77, value: 0.22)
			key = Tone(hue: hue.keys, saturation: 0.62, value: 0.33)
			ink = .white
		} else {
			accent = own ?? Palette.usualAccent
			let isNight = theme == .dark || (theme == .system && isDark)
			back = neutral.mixed(with: .white, isNight ? 0.04 : 0.88)
			key = isNight ? neutral.mixed(with: .white, 0.17) : .white
			ink = isNight ? neutral.mixed(with: .white, 0.95) : neutral
		}
		let below = back.mixed(with: .black, back.luminance > Palette.lightFrom ? Palette.belowLight : Palette.belowDark)
		special = key.mixed(with: below, Palette.commandShare)
		accentInk = Palette.ink(on: accent)
		deep = accent.readable(on: .white, Palette.deepContrast)
		vivid = deep
		pale = Tone.white.mixed(with: accent, 0.1)
		paleInk = accent.readable(on: pale, Palette.textContrast)
		enter = key.mixed(with: accent, 0.32)
		dim = ink.mixed(with: key, 0.4).readable(on: key, Palette.signContrast)
		mark = accent.readable(on: key, Palette.signContrast)
		pressed = key.mixed(with: ink, 0.3)
	}

	/// The dark or the light text, whichever reads best on a color.
	private static func ink(on ground: Tone) -> Tone {
		neutral.contrast(with: ground) >= Tone.white.contrast(with: ground) ? neutral : .white
	}

	private func dress(on fill: Tone, isPill: Bool = false) -> Dress {
		let best = ink.contrast(with: fill) >= Palette.textContrast ? ink : Palette.ink(on: fill)
		return Dress(fill: fill, ink: best.readable(on: fill, Palette.signContrast), isPill: isPill)
	}

	/// How to draw a key.
	/// - Parameters:
	///   - place: Where it stands from the left, 0, to the right, 1.
	///   - isActive: Whether its layer is on.
	public func dress(_ kind: KeyKind, at place: Double = 0, isActive: Bool = false) -> Dress {
		if kind == .character || kind == .text { return Dress(fill: key, ink: ink) }
		let isFloating = style == .floating
		if isActive {
			let isInverted = style == .plain || style == .gradient
			return isInverted ? Dress(fill: ink, ink: back) : Dress(fill: deep, ink: .white, isPill: isFloating)
		}
		switch (style, kind) {
		case (.quiet, _): return Dress(fill: key, ink: kind == .space ? ink : mark)
		case (.plain, .star): return Dress(fill: accent, ink: accentInk)
		case (.plain, .enter): return dress(on: enter)
		case (.gradient, .enter), (.glow, .enter), (.floating, .enter): return dress(on: vivid, isPill: isFloating)
		case (.gradient, _): return dress(on: special.mixed(with: accent, 0.05 + 0.5 * place * place))
		case (_, .space): return Dress(fill: key, ink: ink, isPill: isFloating)
		case (.glow, .star), (.floating, .star): return Dress(fill: pale, ink: paleInk, isPill: isFloating)
		case (.floating, _): return Dress(fill: back, ink: ink.readable(on: back, Palette.textContrast), isPill: true, isBare: true)
		case (.glow, _): return dress(on: special.mixed(with: accent, 0.04))
		case (.plain, _): return Dress(fill: special, ink: ink)
		}
	}
}
