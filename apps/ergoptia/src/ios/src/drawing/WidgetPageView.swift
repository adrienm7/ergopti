// apps/ergoptia/src/ios/src/drawing/WidgetPageView.swift

#if !WIDGETS
	import KeyboardCore
#endif
import SwiftUI
import WidgetKit

/// Draws what a widget shows, the same on the home screen and on the page of the app.
struct WidgetPageView: View {
	let page: WidgetPage
	let size: WidgetSize
	let paint: WidgetPaint
	let look: WidgetCatalog.Look

	var body: some View {
		Group {
			switch size {
			case .inline: inline
			case .circle:
				ZStack { blocks }.frame(maxWidth: .infinity, maxHeight: .infinity)
			case .bar: VStack(alignment: .leading, spacing: 0) { blocks }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
			case .small, .medium, .large, .extra:
				VStack(alignment: .leading, spacing: look.gap) {
					if let head = page.head { WidgetHead(head: head) }
					blocks
				}
				.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
			}
		}
		.environment(\.widgetPaint, paint)
		.environment(\.widgetLook, look)
		// Beyond, a widget that does not grow would only cut its texts.
		.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
		.modifier(Spoken(page: page))
	}

	private var blocks: some View { WidgetBlocks(blocks: page.blocks, size: size) }

	/// iOS takes one text beside the date, and draws it its own way.
	@ViewBuilder
	private var inline: some View {
		if case .text(let text, _, _)? = page.blocks.first { Text(verbatim: text) } else { Text(verbatim: page.spoken) }
	}
}

/// VoiceOver says a widget in one sentence, and its buttons one by one.
private struct Spoken: ViewModifier {
	let page: WidgetPage

	func body(content: Content) -> some View {
		if page.isTouchedInside {
			content.accessibilityElement(children: .contain).accessibilityLabel(Text(verbatim: page.spoken))
		} else {
			content.accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: page.spoken))
		}
	}
}

private struct WidgetHead: View {
	let head: WidgetPage.Head
	@Environment(\.widgetPaint) private var paint

	var body: some View {
		HStack(spacing: 5) {
			Image(systemName: head.symbol).foregroundStyle(paint.accent).widgetAccentable()
			Text(verbatim: head.name).foregroundStyle(paint.color(.dim)).lineLimit(1).layoutPriority(1)
			if !head.about.isEmpty {
				Spacer(minLength: 4)
				Text(verbatim: head.about).foregroundStyle(paint.color(.dim)).fontWeight(.regular).lineLimit(1)
			}
		}
		.font(.caption.weight(.semibold))
		.minimumScaleFactor(0.7)
	}
}

/// The parts of a widget, one under the other.
struct WidgetBlocks: View {
	let blocks: [WidgetPage.Block]
	let size: WidgetSize

	var body: some View {
		ForEach(Array(blocks.enumerated()), id: \.offset) { WidgetBlockView(block: $0.element, size: size) }
	}
}

private struct WidgetBlockView: View {
	let block: WidgetPage.Block
	let size: WidgetSize
	@Environment(\.widgetPaint) private var paint
	@Environment(\.widgetLook) private var look

	private var gap: CGFloat { look?.gap ?? 0 }

	var body: some View {
		switch block {
		case .text(let text, let weight, let ink): WidgetText(text: text, weight: weight, ink: ink)
		case .figure(let value, let unit, let change): WidgetFigure(value: value, unit: unit, change: change)
		case .big(let value, let unit): WidgetBig(value: value, unit: unit, isSmall: size.isOnLockScreen)
		case .line(let values, let first, let last): WidgetLine(values: values, first: first, last: last, fade: look?.fade ?? 0)
		case .bars(let values, let labels, let now): WidgetBars(values: values, labels: labels, now: now)
		case .ring(let share, let value, let unit): WidgetRing(share: share, value: value, unit: unit)
		case .gauge(let share): WidgetGauge(share: share)
		case .parts(let parts, let isNamed): WidgetParts(parts: parts, isNamed: isNamed)
		case .ranks(let parts): WidgetRanks(parts: parts)
		case .week(let days, let labels, let today): WidgetWeek(days: days, labels: labels, today: today)
		case .squares(let levels, let months, let less, let more): WidgetSquares(levels: levels, months: months, less: less, more: more)
		case .keys(let keys): WidgetKeys(keys: keys)
		case .boxes(let boxes, let columns): WidgetBoxes(boxes: boxes, columns: columns)
		case .tiles(let tiles, let columns): WidgetTiles(tiles: tiles, columns: columns)
		case .badge(let symbol, let name, let about, let ink):
			WidgetBadge(symbol: symbol, name: name, about: about, ink: ink, isRound: size == .circle)
		case .key(let text): WidgetTyped(text: text)
		case .button(let text): WidgetButton(text: text)
		case .hands(let fingers, let values, let sides): WidgetHands(fingers: fingers, values: values, sides: sides)
		case .beside(let left, let right):
			HStack(alignment: .center, spacing: gap * 2) {
				VStack(alignment: .leading, spacing: gap) { WidgetBlocks(blocks: left, size: size) }.frame(maxWidth: .infinity, alignment: .leading)
				VStack(alignment: .leading, spacing: gap) { WidgetBlocks(blocks: right, size: size) }.frame(maxWidth: .infinity, alignment: .leading)
			}
			.frame(maxHeight: .infinity)
		}
	}
}
