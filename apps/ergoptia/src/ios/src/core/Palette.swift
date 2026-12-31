// apps/ergoptia/src/ios/src/core/Palette.swift

import Foundation

/// A color, and what derives others from it.
public struct Tone: Equatable, Decodable, Sendable {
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

	/// « #6cb6ff ».
	public var hex: String { parts.reduce("#") { $0 + String(format: "%02x", Int(($1 * 255).rounded())) } }

	/// - Parameter hue: In degrees.
	init(hue: Double, saturation: Double, value: Double) {
		func part(_ offset: Double) -> Double {
			let k = (offset + hue / 60).truncatingRemainder(dividingBy: 6)
			return value - value * saturation * max(0, min(k, 4 - k, 1))
		}
		self.init(red: part(5), green: part(3), blue: part(1))
	}

	/// A color of the shared data, « #6cb6ff ».
	public init(from decoder: Decoder) throws {
		let text = try decoder.singleValueContainer().decode(String.self)
		guard text.hasPrefix("#"), let tone = Tone(hex: String(text.dropFirst())) else { throw KeyboardDataError("no color: \(text)") }
		self = tone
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

	/// The same hue, fuller or brighter; a gray stays one.
	func shade(saturation: Double, value: Double) -> Tone {
		let high = parts.max()!
		let range = high - parts.min()!
		let isGray = high == 0 || range / high < Tone.gray
		return Tone(hue: hue, saturation: isGray ? (high == 0 ? 0 : range / high) : saturation, value: value)
	}

	/// In degrees; 0 for a gray.
	private var hue: Double {
		let high = parts.max()!
		let range = high - parts.min()!
		if range == 0 { return 0 }
		let sixth = high == red
			? (green - blue) / range : high == green ? 2 + (blue - red) / range : 4 + (red - green) / range
		return (sixth * 60 + 360).truncatingRemainder(dividingBy: 360)
	}

	private static let steps = Tuning.Palette.steps
	/// Under this saturation a color is a gray, which must not take a hue.
	private static let gray = Tuning.Palette.gray

	/// A darker shade stays vivid, where black alone would turn orange into brown.
	private func shaded(toward end: Tone, _ share: Double) -> Tone {
		if end == .white { return mixed(with: end, share) }
		let high = parts.max()!
		let range = high - parts.min()!
		guard high > 0, range / high > Tone.gray else { return mixed(with: end, share) }
		return Tone(hue: hue, saturation: min(1, range / high + share), value: high * (1 - share))
	}
}

/// Every color of the keyboard, made from two: an accent and a neutral. The
/// others are lighter or darker shades of them, and each text color is moved
/// until it reads well on what it stands on. No other file holds a color.
public struct Palette: Sendable {
	/// The themes, the first one until the user chooses.
	public enum Theme: String, CaseIterable, Sendable {
		case petrol, blue, violet, rose, red, amber, green, light, dark, system, custom
	}

	/// The user's own colors, each or none: the others come from these.
	public struct Own: Sendable {
		/// The accent, whatever the theme; the rest is for the theme of the user's own colors.
		public var accent: Tone?
		public var back, key, special, ink, enter: Tone?
		/// The color above the keys, for a background that goes from it to `back`.
		public var top: Tone?

		public init() {}

		/// - Parameter color: The color of a setting, or an empty text for none.
		init(_ color: (String) -> String) {
			func tone(_ id: String) -> Tone? { Tone(hex: String(color(id).dropFirst())) }
			(accent, back, key) = (tone("cHot"), tone("cBack"), tone("cKey"))
			(special, ink, enter, top) = (tone("cFn"), tone("cText"), tone("cEnter"), tone("cTop"))
		}
	}

	/// A theme made by hand, whose colors are chosen one by one: the others come from them.
	public struct Ready: Decodable, Identifiable, Sendable {
		public let id: String
		public let name: String
		/// The one it is listed under.
		public let group: String
		let top, back, key, ink, accent: Tone
		/// Whether every key has a line that stands out.
		let strong: Bool
	}

	/// The colors a theme gives, before any of them is moved to read well.
	private struct Given {
		var top: Tone?
		var back, key, ink, accent: Tone
	}

	/// How the keys that are no letter are dressed.
	public enum Style: String, CaseIterable, Sendable {
		case glow, quiet, gradient, floating, plain
	}

	/// How the star key is drawn, whatever the style of the others.
	public enum Star: String, CaseIterable, Sendable {
		case shift
		case shiftEdge = "shift_edge"
		case glow, blue, plain, night, outline, gold, gradient, style

		/// Whether it glows, and whether that glow goes from one color to another.
		public var glows: Bool { self == .shift || self == .shiftEdge || self == .glow }
		public var turns: Bool { self == .shift || self == .shiftEdge }
	}

	/// The color of Enter: a shade of the theme, so that the accent is left to the star and to what is on.
	public enum Enter: String, CaseIterable, Sendable {
		case deep, soft, lighter, pale, neon, accent
	}

	/// The thin line around keys, a shade of what it surrounds.
	public enum Edge: String, CaseIterable, Sendable {
		case auto, lighter, darker, strong, none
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
	public static let textContrast = Double(Tuning.Palette.textContrast)
	public static let signContrast = Tuning.Palette.signContrast
	/// What a line needs to be seen by itself.
	public static let edgeContrast = Double(Tuning.Palette.edgeContrast)
	private static let deepContrast = Tuning.Palette.deepContrast
	/// The background and the keys of the user's own colors until they are chosen, and how far the other keys go to the first.
	static let ownBack = Tone(hex: "0d3338")!
	static let ownKey = Tone(hex: "1f4d53")!
	private static let ownSpecial = Tuning.Palette.ownSpecial
	static let usualAccent = Tone(hex: "6cb6ff")!
	static let neutral = Tone(hex: "14171a")!
	/// The themes of one hue: that of the keys, then that of the accent, in degrees.
	static let hues: [Theme: (keys: Double, accent: Double)] = [
		.petrol: (187, 208), .blue: (218, 208), .violet: (265, 265), .rose: (325, 325), .red: (355, 355), .amber: (32, 38),
		.green: (150, 150)
	]
	/// How dark the keys that write nothing are, on a dark background and on a light one.
	private static let belowDark = Tuning.Palette.belowDark
	private static let belowLight = Tuning.Palette.belowLight
	/// How far the keys that write nothing go towards the letters, at their lightest.
	private static let lightest = Tuning.Palette.lightest
	static let gold = Tone(hex: "ffd166")!
	/// The saturation and the brightness of each shade of Enter.
	private static let enterShades: [Enter: (saturation: Double, value: Double)] = [
		.deep: (0.82, 0.5), .soft: (0.5, 0.72), .lighter: (0.5, 0.48), .pale: (0.12, 0.93), .neon: (0.8, 0.88)
	]
	/// On a light theme Enter is darker, to stand out as much.
	private static let enterByDay = Tuning.Palette.enterByDay
	/// The shadow under a key in relief.
	private static let shadowDark = Tuning.Palette.shadowDark
	private static let shadowLight = Tuning.Palette.shadowLight
	/// The two ends of the glow of the star, and how much of it the star itself takes.
	private static let glowFrom = Tone(hex: "3f9bff")!
	private static let glowTo = Tone(hex: "ff3c50")!
	private static let glowInk = Tuning.Palette.glowInk
	private static let edgeLighter = Tuning.Palette.edgeLighter
	private static let edgeDarker = Tuning.Palette.edgeDarker
	private static let edgeOffer = Tuning.Palette.edgeOffer
	private static let grayOffer = Tuning.Palette.grayOffer
	private static let shadowOffer = Tuning.Palette.shadowOffer
	/// How much a key that swells changes from one end to the other.
	private static let swellLight = Tuning.Palette.swellLight
	private static let swellDark = Tuning.Palette.swellDark
	/// From this luminance a background counts as light.
	private static let lightFrom = Tuning.Palette.lightFrom

	/// The background: `back` below the keys and `top` above them, the same unless the theme goes from one to the other.
	public let top: Tone
	public let back, key, special, ink, dim, pressed, accent, mark, shadow: Tone
	private let accentInk, deep, vivid, pale, paleInk, enter: Tone
	private let style: Style
	public let star: Star
	private let edge: Edge

	/// - Parameters:
	///   - commands: How much darker than the letters the keys that write nothing are, below 0, or lighter, above, in percent.
	///   - vivid: How much of its color Enter takes, in percent.
	///   - own: The user's own colors.
	///   - isDark: Whether the system is in its dark look, for the theme that follows it.
	public init(
		_ theme: Theme, _ style: Style, star: Star = .style, enter shade: Enter = .deep, edge: Edge = .auto,
		commands: Int = -75, vivid share: Int = 100, own: Own = Own(), isDark: Bool
	) {
		self.init(
			Palette.given(theme, own, isDark: isDark), style, star: star, enter: shade, edge: edge, commands: commands, vivid: share,
			own: theme == .custom ? own : nil)
	}

	/// The colors of a ready-made theme, whose accent the user may still change.
	public init(
		_ ready: Ready, _ style: Style, star: Star = .style, enter shade: Enter = .deep, edge: Edge = .auto,
		commands: Int = -75, vivid share: Int = 100, accent: Tone? = nil
	) {
		self.init(
			Given(top: ready.top, back: ready.back, key: ready.key, ink: ready.ink, accent: accent ?? ready.accent), style, star: star,
			enter: shade, edge: ready.strong && edge == .auto ? .strong : edge, commands: commands, vivid: share, own: nil)
	}

	private static func given(_ theme: Theme, _ own: Own, isDark: Bool) -> Given {
		if theme == .custom {
			let key = own.key ?? ownKey
			return Given(
				top: own.top, back: own.back ?? ownBack, key: key, ink: own.ink ?? ink(on: key), accent: own.accent ?? usualAccent)
		}
		if let hue = hues[theme] {
			return Given(
				back: Tone(hue: hue.keys, saturation: 0.77, value: 0.22), key: Tone(hue: hue.keys, saturation: 0.62, value: 0.33),
				ink: .white, accent: own.accent ?? Tone(hue: hue.accent, saturation: 0.55, value: 1))
		}
		let accent = own.accent ?? usualAccent
		guard theme == .dark || (theme == .system && isDark) else {
			return Given(back: neutral.mixed(with: .white, 0.88), key: .white, ink: neutral, accent: accent)
		}
		return Given(
			back: neutral.mixed(with: .white, 0.04), key: neutral.mixed(with: .white, 0.17), ink: neutral.mixed(with: .white, 0.95),
			accent: accent)
	}

	/// - Parameter own: The user's own colors, when they are the theme.
	private init(
		_ given: Given, _ style: Style, star: Star, enter shade: Enter, edge: Edge, commands: Int, vivid share: Int, own: Own?
	) {
		(self.style, self.star, self.edge) = (style, star, edge)
		(back, key, accent) = (given.back, given.key, given.accent)
		top = given.top ?? back
		// The user picks each color alone: a text too close to what it is written on moves to the nearest shade that reads.
		ink = given.ink.readable(on: key, Palette.textContrast)
		let below = back.mixed(with: .black, back.luminance > Palette.lightFrom ? Palette.belowLight : Palette.belowDark)
		let commands = Double(commands) / 100
		special = own.map { [key, back] in $0.special ?? key.mixed(with: back, Palette.ownSpecial) }
			?? (commands < 0 ? key.mixed(with: below, -commands) : key.mixed(with: ink, Palette.lightest * commands))
		shadow = back.mixed(with: .black, back.luminance > Palette.lightFrom ? Palette.shadowLight : Palette.shadowDark)
		accentInk = Palette.ink(on: accent)
		deep = accent.readable(on: .white, Palette.deepContrast)
		let chosen = own?.enter
		vivid = chosen ?? key.mixed(with: Palette.enter(shade, back: back, key: key) ?? deep, Double(share) / 100)
		pale = Tone.white.mixed(with: accent, 0.1)
		paleInk = accent.readable(on: pale, Palette.textContrast)
		enter = chosen ?? key.mixed(with: accent, 0.32)
		dim = ink.mixed(with: key, 0.4).readable(on: key, Palette.signContrast)
		mark = accent.readable(on: key, Palette.signContrast)
		pressed = key.mixed(with: ink, 0.3)
	}

	/// Whether what iOS draws over the keyboard must be light to be seen.
	public var isDark: Bool { back.luminance <= Palette.lightFrom }

	/// The colors the settings give.
	public init(_ settings: Settings, isDark: Bool, needsStrongEdge: Bool) {
		self.init(settings, wearing: settings.theme(isDark: isDark), isDark: isDark, needsStrongEdge: needsStrongEdge)
	}

	/// The colors of a theme, by its name, with everything else as the settings have it.
	public init(_ settings: Settings, wearing theme: String, isDark: Bool, needsStrongEdge: Bool) {
		var edge: Edge = settings.choice("edge")
		if edge == .auto, needsStrongEdge { edge = .strong }
		var own = Own(settings.text)
		// The accent the user chose goes with the theme of the day.
		if theme != settings.text("theme") { own.accent = nil }
		let (style, star, enter): (Style, Star, Enter) = (settings.choice("style"), settings.choice("starStyle"), settings.choice("enterColor"))
		let (commands, vivid) = (settings.number("commands"), settings.number("vivid"))
		if let ready = settings.ready[theme] {
			self.init(ready, style, star: star, enter: enter, edge: edge, commands: commands, vivid: vivid, accent: own.accent)
		} else {
			guard let theme = Theme(rawValue: theme) else { preconditionFailure("no theme \(theme)") }
			self.init(theme, style, star: star, enter: enter, edge: edge, commands: commands, vivid: vivid, own: own, isDark: isDark)
		}
	}

	/// The accent of the app's own pages, as dark or as light as their text needs on white or on black.
	public static func pageAccent(isDark: Bool) -> Tone {
		usualAccent.readable(on: isDark ? neutral.mixed(with: .white, 0.15) : .white, textContrast)
	}

	/// The dark or the light text, whichever reads best on a color.
	private static func ink(on ground: Tone) -> Tone {
		neutral.contrast(with: ground) >= Tone.white.contrast(with: ground) ? neutral : .white
	}

	/// The shade of Enter, of the hue of the theme; nil for the accent.
	private static func enter(_ shade: Enter, back: Tone, key: Tone) -> Tone? {
		guard let shade = enterShades[shade] else { return nil }
		let isDay = back.luminance > lightFrom
		return (isDay ? back : key).shade(saturation: shade.saturation, value: shade.value * (isDay ? enterByDay : 1))
	}

	/// The line around a fill, or nil for none.
	public func edge(of fill: Tone) -> Tone? {
		let isLighter = edge == .lighter || (edge == .auto && back.luminance <= Palette.lightFrom)
		if edge == .none { return nil }
		// One that must stand out is told from the background, whatever it surrounds.
		if edge == .strong { return fill.mixed(with: ink, Palette.edgeLighter).readable(on: back, Palette.edgeContrast) }
		return fill.mixed(with: isLighter ? .white : .black, isLighter ? Palette.edgeLighter : Palette.edgeDarker)
	}

	/// What is written straight on the background, whatever the keys look like, and a fainter one.
	public var inkOnBack: Tone { onGround(ink, Palette.textContrast) }
	public var dimOnBack: Tone { onGround(dim, Palette.edgeContrast) }

	/// How full the color of a language is.
	private static let languageFull = Tuning.Palette.languageFull

	/// The color of a language on the keys.
	public func color(of language: Language) -> Tone {
		Tone(hue: 360 * language.hue, saturation: Palette.languageFull, value: 1).readable(on: key, Palette.textContrast)
	}

	/// The color itself, or its nearest shade that reads both above and below the keys.
	private func onGround(_ color: Tone, _ least: Double) -> Tone {
		let low = color.readable(on: back, least)
		if top == back || low.contrast(with: top) >= least { return low }
		let high = color.readable(on: top, least)
		if high.contrast(with: back) >= least { return high }
		// Two ends too far apart for any shade of it: the one of black and white that reads best where it reads worst.
		func worst(_ ink: Tone) -> Double { min(ink.contrast(with: back), ink.contrast(with: top)) }
		return worst(.black) >= worst(.white) ? .black : .white
	}

	/// The end of a key that swells, at its top when the key is light and at its bottom when it is dark: away from the
	/// letter, which only reads better on it.
	public func swelled(_ fill: Tone) -> (tone: Tone, isAtTop: Bool) {
		let isLight = fill.luminance > Palette.lightFrom
		return (isLight ? fill.mixed(with: .white, Palette.swellLight) : fill.mixed(with: .black, Palette.swellDark), isLight)
	}
	/// What is written on the color of the letters.
	public var inkOnInk: Tone { back.readable(on: ink, Palette.textContrast) }

	private func starDress() -> Dress {
		let fill = star == .night ? deep.mixed(with: .black, 0.45) : special
		let ink = star == .plain ? self.ink : star == .gold ? Palette.gold : accent
		return Dress(fill: fill, ink: ink.readable(on: fill, Palette.signContrast))
	}

	/// The colors of the glow around the star, at a point of its turn, and what the star itself then wears.
	/// - Parameters:
	///   - turn: From 0, blue, to 1, red.
	///   - risen: How far it has come in, from 0 to 1.
	public func glow(turn: Double, risen: Double, on fill: Tone) -> (halo: Tone, ink: Tone) {
		let halo = Palette.glowFrom.mixed(with: Palette.glowTo, turn)
		let ink = starDress().ink.mixed(with: halo.mixed(with: .white, Palette.glowInk), risen)
		return (halo, ink.readable(on: fill, Palette.signContrast))
	}

	/// The two colors of a star drawn as a gradient.
	public func gradient(on fill: Tone) -> [Tone] {
		[Palette.glowFrom, Palette.glowTo].map { $0.readable(on: fill, Palette.signContrast) }
	}

	private func dress(on fill: Tone, isPill: Bool = false) -> Dress {
		let best = ink.contrast(with: fill) >= Palette.textContrast ? ink : Palette.ink(on: fill)
		return Dress(fill: fill, ink: best.readable(on: fill, Palette.signContrast), isPill: isPill)
	}

	/// The key that writes an offer of the bar, drawn beside it: the star, or Space.
	/// - Parameter isLight: Whether the whole offer takes its color, for which Space wears that of Enter.
	public func offer(isStar: Bool, isLight: Bool) -> Dress {
		let dress = isStar ? self.dress(.star) : self.dress(on: isLight ? self.dress(.enter).fill : special)
		guard isLight else { return dress }
		// Its text is written on that color too: one of medium brightness, on which no ink reads enough, moves.
		let fill = dress.fill.readable(on: Palette.ink(on: dress.fill), Palette.textContrast)
		return Dress(fill: fill, ink: dress.ink.readable(on: fill, Palette.textContrast))
	}

	/// What a key would add to the letters typed, on an offer: gray beside them, and read as well as any text.
	public func left(on dress: Dress) -> Tone { dress.ink.mixed(with: dress.fill, Palette.grayOffer).readable(on: dress.fill, Palette.textContrast) }

	/// The line between that key and its offer, and the shadow under it when it is a small key.
	public func line(on dress: Dress) -> Tone { dress.fill.mixed(with: dress.ink, Palette.edgeOffer) }
	public func under(_ dress: Dress) -> Tone { dress.fill.mixed(with: .black, Palette.shadowOffer) }

	/// The edge of a key that selects some text, seen by itself.
	public func selection(on fill: Tone) -> Tone { accent.readable(on: fill, Palette.signContrast) }

	/// The key that keeps a layer open.
	public var opener: Dress { Dress(fill: accent, ink: accentInk.readable(on: accent, Palette.textContrast)) }

	/// How to draw a key.
	/// - Parameters:
	///   - place: Where it stands from the left, 0, to the right, 1.
	///   - isActive: Whether its layer is on.
	public func dress(_ kind: KeyKind, at place: Double = 0, isActive: Bool = false) -> Dress {
		if kind == .character || kind == .text { return Dress(fill: key, ink: ink) }
		let isFloating = style == .floating
		if isActive {
			let isInverted = style == .plain || style == .gradient
			return isInverted ? Dress(fill: ink, ink: inkOnInk) : Dress(fill: deep, ink: .white, isPill: isFloating)
		}
		if kind == .star, star != .style { return starDress() }
		switch (style, kind) {
		case (.quiet, _): return Dress(fill: key, ink: kind == .space ? ink : mark)
		case (.plain, .star): return Dress(fill: accent, ink: accentInk)
		case (.plain, .enter): return dress(on: enter)
		case (.gradient, .enter), (.glow, .enter), (.floating, .enter): return dress(on: vivid, isPill: isFloating)
		case (.gradient, _): return dress(on: special.mixed(with: accent, 0.05 + 0.5 * place * place))
		case (_, .space): return Dress(fill: key, ink: ink, isPill: isFloating)
		case (.glow, .star), (.floating, .star): return Dress(fill: pale, ink: paleInk, isPill: isFloating)
		case (.floating, _): return Dress(fill: back, ink: inkOnBack, isPill: true, isBare: true)
		case (.glow, _): return dress(on: special.mixed(with: accent, 0.04))
		case (.plain, _): return dress(on: special)
		}
	}
}

/// How a key looks that does an action of a layer: the sign of what it does, and a ground of its own for one that selects
/// some text (DeedLook.java).
public struct DeedLook {
	/// The sign, or nil when a text says it.
	public let sign: SignPath?
	public let text: String?
	public let fill, ink: Tone
	/// Whether it selects: an edge says so too, for who does not see the color.
	public let selects: Bool

	/// - Parameter deed: Nil for a key that does nothing.
	public init(_ palette: Palette, _ deed: HeldLayer.Deed?, _ signs: ActionSigns, _ layer: HeldLayer) {
		var (sign, text): (SignPath?, String?) = (nil, nil)
		var (selects, isOff, isCount) = (false, false, false)
		switch deed {
		case nil, .act(KeyboardModel.nothing, _): isOff = true
		case .refused(_, let action): (sign, isOff) = (action.flatMap { signs[layer.move($0)] }, true)
		case .count(let count): (text, isCount) = ("×\(count)", true)
		case .act(let action, _)?:
			(sign, selects) = (signs[action], signs.selects(action))
			if sign == nil { text = layer.name(.act(action, repeats: false)) }
		}
		(self.sign, self.text, self.selects) = (sign, text, selects)
		fill = selects ? palette.key.mixed(with: palette.accent, Tuning.LayerHold.tint) : isCount ? palette.special : palette.key
		let read = palette.ink.readable(on: fill, Palette.textContrast)
		ink = isOff ? read.mixed(with: fill, Tuning.LayerHold.off) : read
	}
}
