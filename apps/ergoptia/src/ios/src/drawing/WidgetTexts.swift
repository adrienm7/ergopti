// apps/ergoptia/src/ios/src/drawing/WidgetTexts.swift

#if !WIDGETS
	import KeyboardCore
#endif
import SwiftUI
import WidgetKit

extension View {
	/// A tile of a widget, with the corners of its family.
	fileprivate func onTile(_ paint: WidgetPaint, _ corner: CGFloat = 10) -> some View {
		background(paint.tile, in: RoundedRectangle(cornerRadius: corner, style: .continuous))
	}
}

struct WidgetText: View {
	let text: String
	let weight: WidgetPage.Weight
	let ink: WidgetPage.Ink
	@Environment(\.widgetPaint) private var paint

	private var font: Font {
		switch weight {
		case .huge: return .system(.largeTitle, design: .rounded).weight(.bold)
		case .title: return .headline
		case .line: return .subheadline
		case .small: return .caption
		}
	}

	var body: some View {
		Text(verbatim: text).font(font).foregroundStyle(paint.color(ink))
			.lineLimit(weight == .huge || weight == .small ? 1 : nil).minimumScaleFactor(0.5)
			.frame(maxWidth: .infinity, alignment: .leading)
	}
}

struct WidgetFigure: View {
	let value, unit: String
	let change: WidgetPage.Change?
	@Environment(\.widgetPaint) private var paint

	var body: some View {
		HStack(alignment: .firstTextBaseline, spacing: 4) {
			Text(verbatim: value).font(.system(.title, design: .rounded).weight(.bold)).foregroundStyle(paint.color(.ink)).layoutPriority(2)
			Text(verbatim: unit).font(.caption).foregroundStyle(paint.color(.dim)).layoutPriority(1)
			if let change {
				Spacer(minLength: 2)
				WidgetChange(text: change.text, way: change.way)
				if !change.against.isEmpty { Text(verbatim: change.against).font(.caption2).foregroundStyle(paint.color(.dim)) }
			}
		}
		.lineLimit(1)
		.minimumScaleFactor(0.6)
	}
}

/// A change with an arrow that says its way: its color never does it alone.
private struct WidgetChange: View {
	let text: String
	let way: Int
	@Environment(\.widgetPaint) private var paint

	var body: some View {
		HStack(spacing: 2) {
			if way != 0 { Image(systemName: way > 0 ? "arrow.up" : "arrow.down").imageScale(.small) }
			Text(verbatim: text)
		}
		.font(.caption.weight(.semibold))
		.foregroundStyle(paint.color(.ink))
		.padding(.horizontal, 6).padding(.vertical, 2)
		.background(paint.tile, in: Capsule())
		.fixedSize()
	}
}

struct WidgetBig: View {
	let value, unit: String
	let isSmall: Bool
	@Environment(\.widgetPaint) private var paint

	var body: some View {
		VStack(spacing: 0) {
			Text(verbatim: value).font(.system(isSmall ? .title2 : .largeTitle, design: .rounded).weight(.bold)).foregroundStyle(paint.color(.ink))
			if !unit.isEmpty { Text(verbatim: unit).font(isSmall ? .caption2 : .subheadline).foregroundStyle(paint.color(.dim)) }
		}
		.lineLimit(1)
		.minimumScaleFactor(0.4)
		.frame(maxWidth: .infinity, maxHeight: .infinity)
	}
}

struct WidgetBadge: View {
	let symbol, name, about: String
	let ink: WidgetPage.Ink
	let isRound: Bool
	@Environment(\.widgetPaint) private var paint

	private var texts: some View {
		VStack(alignment: isRound ? .center : .leading, spacing: 0) {
			if !name.isEmpty { Text(verbatim: name).font(.headline).foregroundStyle(paint.color(.ink)) }
			if !about.isEmpty { Text(verbatim: about).font(.caption2).foregroundStyle(paint.color(.dim)) }
		}
		.lineLimit(isRound ? 1 : 2)
		.minimumScaleFactor(0.6)
	}

	private var sign: some View { Image(systemName: symbol).foregroundStyle(paint.color(ink)).widgetAccentable() }

	var body: some View {
		if isRound {
			VStack(spacing: 0) {
				sign.font(name.isEmpty ? .title2 : .caption)
				texts
			}
			.padding(4)
		} else {
			HStack(spacing: 8) {
				sign.font(.title2)
				texts
			}
		}
	}
}

/// What the user types, drawn as a key.
struct WidgetTyped: View {
	let text: String
	@Environment(\.widgetPaint) private var paint

	var body: some View {
		Text(verbatim: text).font(.system(.title3, design: .monospaced).weight(.semibold)).foregroundStyle(paint.color(.ink)).lineLimit(1)
			.minimumScaleFactor(0.6)
			.padding(.horizontal, 10).padding(.vertical, 4).onTile(paint)
	}
}

/// It says where the touch of the widget leads: the whole of it is the button.
struct WidgetButton: View {
	let text: String
	@Environment(\.widgetPaint) private var paint

	var body: some View {
		Text(verbatim: text).font(.subheadline.weight(.semibold)).foregroundStyle(paint.onAccent).lineLimit(1).minimumScaleFactor(0.7)
			.padding(.horizontal, 12).padding(.vertical, 5)
			.background(paint.button, in: Capsule())
			.widgetAccentable()
			.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
	}
}

/// Numbers side by side, each on its tile.
struct WidgetBoxes: View {
	let boxes: [WidgetPage.Box]
	let columns: Int
	@Environment(\.widgetPaint) private var paint
	@Environment(\.widgetLook) private var look

	var body: some View {
		WidgetGrid(count: boxes.count, columns: columns, gap: look?.gap ?? 0) { box(boxes[$0]) }
	}

	private func box(_ box: WidgetPage.Box) -> some View {
		VStack(alignment: .leading, spacing: 1) {
			if !box.name.isEmpty || !box.symbol.isEmpty {
				HStack(spacing: 3) {
					if !box.symbol.isEmpty { Image(systemName: box.symbol).foregroundStyle(paint.accent).widgetAccentable() }
					if !box.name.isEmpty { Text(verbatim: box.name).foregroundStyle(paint.color(.dim)) }
				}
				.font(.caption2.weight(.semibold))
			}
			HStack(alignment: .firstTextBaseline, spacing: 3) {
				Text(verbatim: box.value).font(.system(.headline, design: .rounded)).foregroundStyle(paint.color(.ink)).layoutPriority(1)
				if box.way != 0 { WidgetChange(text: box.note, way: box.way) }
			}
			if !box.unit.isEmpty { Text(verbatim: box.unit).font(.caption2).foregroundStyle(paint.color(.dim)) }
			if box.way == 0, !box.note.isEmpty { Text(verbatim: box.note).font(.caption2).foregroundStyle(paint.color(.dim)) }
		}
		.lineLimit(1)
		.minimumScaleFactor(0.5)
		.padding(.horizontal, 7).padding(.vertical, 4)
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
		.onTile(paint)
	}
}

/// Rows of parts of the same size: iOS draws a lazy grid only as tall as what it holds.
struct WidgetGrid<Content: View>: View {
	let count, columns: Int
	let gap: CGFloat
	@ViewBuilder let content: (Int) -> Content

	var body: some View {
		VStack(spacing: gap) {
			ForEach(Array(stride(from: 0, to: count, by: columns)), id: \.self) { first in
				HStack(spacing: gap) {
					ForEach(first..<first + columns, id: \.self) { at in
						if at < count { content(at) } else { Color.clear }
					}
				}
			}
		}
	}
}

/// What a touch does, one tile each.
struct WidgetTiles: View {
	let tiles: [WidgetPage.Tile]
	let columns: Int
	@Environment(\.widgetPaint) private var paint
	@Environment(\.widgetLook) private var look

	var body: some View {
		WidgetGrid(count: tiles.count, columns: columns, gap: look?.gap ?? 0) { at in
			let tile = tiles[at]
			Touchable(link: tile.link) { face(tile) }
				.accessibilityLabel(Text(verbatim: tile.spoken))
				.accessibilityAddTraits(tile.isOn ? .isSelected : [])
		}
	}

	/// iOS keeps nothing of the colors of a theme where it tints the widgets.
	private func colors(_ tile: WidgetPage.Tile) -> WidgetPage.ThemeColors? { paint.tones == nil ? nil : tile.theme }

	private func face(_ tile: WidgetPage.Tile) -> some View {
		let theme = colors(tile)
		let isSign = tile.symbol.isEmpty && tile.text.count <= 2
		return HStack(spacing: 5) {
			if let theme, !tile.isOn { Circle().fill(Color(theme.accent)).frame(width: 9, height: 9) }
			if !tile.symbol.isEmpty {
				Image(systemName: tile.symbol).foregroundStyle(theme.map { Color($0.ink) } ?? paint.accent).imageScale(.small).widgetAccentable()
			}
			Text(verbatim: tile.text).font(isSign ? .title3 : .caption.weight(.medium)).foregroundStyle(theme.map { Color($0.ink) } ?? paint.color(.ink))
				.lineLimit(isSign ? 1 : 2).minimumScaleFactor(0.6).multilineTextAlignment(.leading)
		}
		.padding(isSign ? 0 : 6)
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.background(theme.map { Color($0.back) } ?? paint.tile, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
		.overlay {
			RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(tile.isOn ? paint.accent : .clear, lineWidth: 2)
		}
		.contentShape(Rectangle())
	}
}
