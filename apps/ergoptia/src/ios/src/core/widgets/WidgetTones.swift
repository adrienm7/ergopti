// apps/ergoptia/src/ios/src/core/widgets/WidgetTones.swift

/// The four colors of a theme that a widget is made from, and the one above the keys.
public struct ThemeTones: Codable, Equatable, Sendable {
	let top, back, key, ink, accent: Tone

	/// They are written as a screen shows them, and must come back the same.
	init(top: Tone, back: Tone, key: Tone, ink: Tone, accent: Tone) {
		(self.top, self.back, self.key, self.ink, self.accent) = (top.rounded, back.rounded, key.rounded, ink.rounded, accent.rounded)
	}
}

/// The colors of a widget, made from those of a theme by the rules of widgets.md: each text reads at AAA on the widget and
/// on its tiles, whatever the wallpaper behind.
public struct WidgetTones: Equatable, Sendable {
	/// WCAG AAA for a text, and what the mark of a chart needs.
	private static let textContrast = Double(Tuning.Palette.textContrast)
	private static let markContrast = Tuning.Palette.signContrast
	private static let whole = 100
	private static let heatStep = 0.02

	/// The share of the background that hides the wallpaper, in percent.
	public let opacity: Int
	/// The background, above and below, the tiles, and what a chart has not reached yet.
	public let top, back, tile, track: Tone
	public let ink, dim, accentText: Tone
	/// The marks of a chart, and the one that stands out.
	public let accent, warm: Tone
	/// The parts of a whole, and the days of a year from the least to the most.
	public let series, levels: [Tone]
	private let heatFrom: Double

	/// - Parameter transparency: What the user asks, in percent of what stays readable.
	public init(_ theme: ThemeTones, transparency: Int, catalog: WidgetCatalog) {
		let rules = catalog.tones
		let isLight = Tone.black.contrast(with: theme.back) > Tone.white.contrast(with: theme.back)
		let end = isLight ? Tone.black : .white
		let back = theme.back
		let top = theme.top != back ? theme.top : back.met(theme.key, isLight ? rules.topLight : rules.top)
		// From the end nearer to the text: a tile shows on both.
		let near = isLight ? back : top
		let tile = near.met(theme.ink, rules.tile)
		func reads(_ color: Tone, _ opacity: Int, _ least: Double) -> Bool {
			let through = 1 - Double(opacity) / Double(WidgetTones.whole)
			return [Tone.white, .black].allSatisfy { wall in
				[top, back].allSatisfy { color.contrast(with: $0.met(wall, through)) >= least }
			}
		}
		var least = WidgetTones.whole
		while least >= rules.opacityStep, reads(end, least - rules.opacityStep, WidgetTones.textContrast) { least -= rules.opacityStep }
		let opacity = WidgetTones.whole - Figures.half(Double((WidgetTones.whole - least) * transparency) / Double(WidgetTones.whole))
		/// The color itself, or its nearest shade that reads on every ground.
		func shade(_ color: Tone, _ contrast: Double) -> Tone {
			for step in 0..<rules.shades {
				let tried = color.shaded(toward: end, Double(step) / Double(rules.shades)).rounded
				if reads(tried, opacity, contrast), tried.contrast(with: tile) >= contrast { return tried }
			}
			return end
		}
		(self.opacity, self.top, self.back, self.tile) = (opacity, top, back, tile)
		track = near.met(theme.ink, rules.track)
		ink = shade(theme.ink, WidgetTones.textContrast)
		dim = shade(theme.ink.met(top, rules.dim), WidgetTones.textContrast)
		accentText = shade(theme.accent, WidgetTones.textContrast)
		accent = shade(theme.accent, WidgetTones.markContrast)
		warm = shade(catalog.warm, WidgetTones.markContrast)
		series = [accent, warm] + rules.series.map { [top, ink] in top.met(ink, $0) }
		levels = [track] + rules.levels.map { [track, accent] in track.met(accent, $0) }
		heatFrom = rules.heat
	}

	/// The color of a key pressed this often, from 0 to 1 for the most used one; one never pressed is a plain tile.
	/// It stops where its letter would no longer read.
	public func heat(_ share: Double?) -> Tone {
		guard let share else { return warm }
		for left in stride(from: share, to: 0, by: -WidgetTones.heatStep) {
			let fill = tile.met(accent, heatFrom + (1 - heatFrom) * left)
			if WidgetTones.on(fill).contrast(with: fill) >= WidgetTones.textContrast { return fill }
		}
		return tile
	}

	/// What is written on a mark.
	public static func on(_ mark: Tone) -> Tone { Tone.ink(on: mark) }
}

extension Tone {
	/// The color a screen shows: both phones then find the same shade the first to read.
	var rounded: Tone {
		func part(_ value: Double) -> Double { (value * 255).rounded() / 255 }
		return Tone(red: part(red), green: part(green), blue: part(blue))
	}

	fileprivate func met(_ other: Tone, _ share: Double) -> Tone { mixed(with: other, share).rounded }
}
