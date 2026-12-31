// apps/ergoptia/src/ios/src/drawing/WidgetPaint.swift

#if !WIDGETS
	import KeyboardCore
#endif
import SwiftUI

extension Color {
	init(_ tone: Tone) { self.init(.sRGB, red: tone.red, green: tone.green, blue: tone.blue) }
}

/// The colors of a widget: those of the keyboard, or those iOS gives when it tints the widgets, on the lock screen and in
/// StandBy at night. It then keeps nothing of a color but how opaque it is, so that each part has its own.
struct WidgetPaint {
	/// Nil where iOS chooses, and before the app gave the colors of the keyboard.
	let tones: WidgetTones?
	private let share: WidgetCatalog.Tinted
	/// The measures of the marks of a chart.
	let marks: WidgetCatalog.Marks

	init(tones: WidgetTones?, catalog: WidgetCatalog) { (self.tones, share, marks) = (tones, catalog.tinted, catalog.look.marks) }

	func color(_ ink: WidgetPage.Ink) -> Color {
		guard let tones else { return ink == .dim ? .secondary : .primary }
		switch ink {
		case .ink: return Color(tones.ink)
		case .dim: return Color(tones.dim)
		case .accent: return Color(tones.accentText)
		case .warm: return Color(tones.warm)
		}
	}

	private func color(_ tone: KeyPath<WidgetTones, Tone>, _ opacity: Double) -> Color {
		tones.map { Color($0[keyPath: tone]) } ?? .primary.opacity(opacity)
	}

	var tile: Color { color(\.tile, share.tile) }
	var track: Color { color(\.track, share.track) }
	/// The marks of a chart, and the one that stands out.
	var accent: Color { color(\.accent, 1) }
	var warm: Color { color(\.warm, 1) }
	/// The bars that are not of now: iOS leaves them only their opacity to differ.
	var bar: Color { color(\.accent, share.series[1]) }

	private func one(_ of: KeyPath<WidgetTones, [Tone]>, _ at: Int, _ shares: [Double]) -> Color {
		guard let all = tones?[keyPath: of] else { return .primary.opacity(shares[min(at, shares.count - 1)]) }
		return Color(all[min(at, all.count - 1)])
	}

	func series(_ at: Int) -> Color { one(\.series, at, share.series) }
	func level(_ at: Int) -> Color { one(\.levels, at, share.levels) }

	/// A key of a picture, and its letter.
	func cap(_ heat: Double?) -> (fill: Color, ink: Color) {
		guard let tones else { return (.primary.opacity(heat.map { max(share.tile, $0 * share.heat) } ?? share.heat), .primary) }
		let fill = tones.heat(heat)
		return (Color(fill), Color(WidgetTones.on(fill)))
	}

	/// What is written on a mark of the accent.
	var onAccent: Color { tones.map { Color(WidgetTones.on($0.accent)) } ?? .primary }
	/// The ground of a button and of a mark with a sign on it.
	var button: Color { color(\.accent, share.heat) }

	/// The background, from its top to its bottom.
	var ground: AnyShapeStyle {
		guard let tones else { return AnyShapeStyle(.background) }
		return AnyShapeStyle(LinearGradient(colors: [Color(tones.top), Color(tones.back)], startPoint: .top, endPoint: .bottom))
	}
}

private struct WidgetPaintKey: EnvironmentKey {
	static var defaultValue: WidgetPaint {
		do { return WidgetPaint(tones: nil, catalog: try WidgetFiles.catalog()) } catch { fatalError("no catalog of the widgets: \(error)") }
	}
}
private struct WidgetLookKey: EnvironmentKey { static let defaultValue: WidgetCatalog.Look? = nil }

extension EnvironmentValues {
	var widgetPaint: WidgetPaint {
		get { self[WidgetPaintKey.self] }
		set { self[WidgetPaintKey.self] = newValue }
	}

	/// The measures both phones draw by.
	var widgetLook: WidgetCatalog.Look? {
		get { self[WidgetLookKey.self] }
		set { self[WidgetLookKey.self] = newValue }
	}
}
