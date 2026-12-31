// apps/ergoptia/src/ios/src/drawing/WidgetCharts.swift

#if !WIDGETS
	import KeyboardCore
#endif
import SwiftUI
import WidgetKit

/// The names under a chart.
private struct Labels: View {
	let labels: [String]
	/// The one that stands out by its weight too.
	var now: Int?
	@Environment(\.widgetPaint) private var paint

	var body: some View {
		HStack(spacing: 0) {
			ForEach(Array(labels.enumerated()), id: \.offset) { at, label in
				// A name wider than its bar goes over the empty ones beside it.
				Text(verbatim: label).font(.caption2.weight(at == now ? .bold : .regular)).foregroundStyle(paint.color(at == now ? .ink : .dim))
					.fixedSize().frame(maxWidth: .infinity)
			}
		}
	}
}

/// A line through what is known: a day without a number is a hole, never a zero.
struct WidgetLine: View {
	let values: [Double?]
	let first, last: String
	/// The share of the accent under the line.
	let fade: Double
	@Environment(\.widgetPaint) private var paint
	private static let width: CGFloat = 2.5
	private static let dot: CGFloat = 7

	/// The points that follow each other, by their places from 0 to 1.
	private struct Stroke: Shape {
		let values: [Double?]
		let isFilled: Bool

		func path(in rect: CGRect) -> Path {
			var path = Path()
			var run: [CGPoint] = []
			func end() {
				if run.count > 1 {
					path.addLines(run)
					if isFilled {
						path.addLine(to: CGPoint(x: run.last!.x, y: rect.maxY))
						path.addLine(to: CGPoint(x: run[0].x, y: rect.maxY))
						path.closeSubpath()
					}
				} else if let alone = run.first, !isFilled {
					path.addEllipse(in: CGRect(x: alone.x - 1, y: alone.y - 1, width: 2, height: 2))
				}
				run = []
			}
			for (at, value) in values.enumerated() {
				if let value { run.append(WidgetLine.point(at, value, of: values.count, in: rect)) } else { end() }
			}
			end()
			return path
		}
	}

	private static func point(_ at: Int, _ value: Double, of count: Int, in rect: CGRect) -> CGPoint {
		CGPoint(x: rect.minX + rect.width * (count > 1 ? Double(at) / Double(count - 1) : 0.5), y: rect.maxY - rect.height * value)
	}

	var body: some View {
		VStack(spacing: 2) {
			ZStack {
				Stroke(values: values, isFilled: true)
					.fill(LinearGradient(colors: [paint.accent.opacity(fade), paint.accent.opacity(0)], startPoint: .top, endPoint: .bottom))
				Stroke(values: values, isFilled: false)
					.stroke(paint.accent, style: StrokeStyle(lineWidth: WidgetLine.width, lineCap: .round, lineJoin: .round)).widgetAccentable()
				if let at = values.lastIndex(where: { $0 != nil }), let value = values[at] {
					GeometryReader { room in
						Circle().fill(paint.warm).frame(width: WidgetLine.dot, height: WidgetLine.dot)
							.position(WidgetLine.point(at, value, of: values.count, in: CGRect(origin: .zero, size: room.size)))
					}
				}
			}
			.padding(WidgetLine.dot / 2)
			.frame(minHeight: 12, maxHeight: .infinity)
			if !first.isEmpty || !last.isEmpty {
				HStack {
					Text(verbatim: first)
					Spacer(minLength: 4)
					Text(verbatim: last)
				}
				.font(.caption2).foregroundStyle(paint.color(.dim)).lineLimit(1).minimumScaleFactor(0.7)
			}
		}
		.frame(maxHeight: .infinity)
	}
}

struct WidgetBars: View {
	let values: [Double?]
	let labels: [String]
	let now: Int
	@Environment(\.widgetPaint) private var paint
	/// The least a bar shows, so that a small number is not taken for none.
	private static let least: CGFloat = 3

	var body: some View {
		VStack(spacing: 2) {
			GeometryReader { room in
				let step = room.size.width / CGFloat(max(1, values.count))
				let width = min(step * 0.7, 22)
				HStack(alignment: .bottom, spacing: 0) {
					ForEach(Array(values.enumerated()), id: \.offset) { at, value in
						// Without a number there is a track, not a bar: the two do not say the same.
						RoundedRectangle(cornerRadius: min(4, width / 2), style: .continuous)
							.fill(value == nil ? paint.track : at == now ? paint.warm : paint.bar)
							.frame(width: width, height: max(WidgetBars.least, room.size.height * (value ?? 0)))
							.widgetAccentable(at == now)
							.frame(width: step)
					}
				}
				.frame(width: room.size.width, height: room.size.height, alignment: .bottom)
			}
			.frame(minHeight: 14)
			Labels(labels: labels, now: labels.count == 7 ? now : nil)
		}
		.frame(maxHeight: .infinity)
	}
}

struct WidgetRing: View {
	let share: Double
	let value, unit: String
	@Environment(\.widgetPaint) private var paint

	var body: some View {
		GeometryReader { room in
			let side = min(room.size.width, room.size.height)
			let width = max(4, side * 0.11)
			ZStack {
				Circle().inset(by: width / 2).stroke(paint.track, lineWidth: width)
				Circle().inset(by: width / 2).trim(from: 0, to: min(1, share))
					.stroke(share >= 1 ? paint.warm : paint.accent, style: StrokeStyle(lineWidth: width, lineCap: .round))
					.rotationEffect(.degrees(-90)).widgetAccentable()
				VStack(spacing: 0) {
					Text(verbatim: value).font(.system(size: side * 0.27, weight: .bold, design: .rounded)).foregroundStyle(paint.color(.ink))
					if !unit.isEmpty { Text(verbatim: unit).font(.caption2).foregroundStyle(paint.color(.dim)) }
				}
				.lineLimit(1).minimumScaleFactor(0.4).padding(width * 1.4)
			}
			.frame(width: side, height: side)
			.frame(maxWidth: .infinity, maxHeight: .infinity)
		}
		.frame(minHeight: 30)
	}
}

struct WidgetGauge: View {
	let share: Double
	@Environment(\.widgetPaint) private var paint

	var body: some View {
		GeometryReader { room in
			Capsule().fill(paint.track)
				.overlay(alignment: .leading) { Capsule().fill(paint.accent).frame(width: room.size.width * share).widgetAccentable() }
		}
		.frame(height: 8)
		.frame(maxHeight: .infinity, alignment: .bottom)
	}
}

/// The parts of a whole on one bar, each with its name and its share: a color alone would not tell them.
struct WidgetParts: View {
	let parts: [WidgetPage.Part]
	let isNamed: Bool
	@Environment(\.widgetPaint) private var paint
	private static let gap: CGFloat = 2

	var body: some View {
		VStack(alignment: .leading, spacing: 5) {
			GeometryReader { room in
				let shown = parts.enumerated().filter { $1.share > 0 }
				let free = room.size.width - WidgetParts.gap * CGFloat(max(0, shown.count - 1))
				HStack(spacing: WidgetParts.gap) {
					ForEach(shown, id: \.offset) { at, part in
						RoundedRectangle(cornerRadius: 3, style: .continuous).fill(paint.series(at)).frame(width: max(1, free * CGFloat(part.share) / 100))
							.widgetAccentable(at == 0)
					}
				}
			}
			.frame(height: 12)
			if isNamed {
				ForEach(Array(parts.enumerated()), id: \.offset) { at, part in
					HStack(spacing: 5) {
						Circle().fill(paint.series(at)).frame(width: 8, height: 8)
						Text(verbatim: part.name).foregroundStyle(paint.color(.dim))
						Spacer(minLength: 4)
						Text(verbatim: part.value).foregroundStyle(paint.color(.ink)).fontWeight(.semibold)
					}
					.font(.caption).lineLimit(1).minimumScaleFactor(0.6)
				}
			}
		}
		.frame(maxHeight: .infinity, alignment: .center)
	}
}

/// The parts of a whole, each with its bar.
struct WidgetRanks: View {
	let parts: [WidgetPage.Part]
	@Environment(\.widgetPaint) private var paint

	var body: some View {
		VStack(alignment: .leading, spacing: 5) {
			ForEach(Array(parts.enumerated()), id: \.offset) { at, part in
				VStack(alignment: .leading, spacing: 1) {
					HStack {
						Text(verbatim: part.name).foregroundStyle(paint.color(.dim))
						Spacer(minLength: 4)
						Text(verbatim: part.value).foregroundStyle(paint.color(.ink)).fontWeight(.semibold)
					}
					.font(.caption2).lineLimit(1).minimumScaleFactor(0.6)
					GeometryReader { room in
						Capsule().fill(paint.track).overlay(alignment: .leading) {
							Capsule().fill(at == 0 ? paint.accent : paint.bar).frame(width: room.size.width * CGFloat(part.share) / 100).widgetAccentable(at == 0)
						}
					}
					.frame(height: 5)
				}
			}
		}
		.frame(maxHeight: .infinity)
	}
}

struct WidgetWeek: View {
	let days: [Bool?]
	let labels: [String]
	let today: Int
	@Environment(\.widgetPaint) private var paint
	private static let side: CGFloat = 16

	var body: some View {
		VStack(spacing: 2) {
			HStack(spacing: 0) {
				ForEach(Array(days.enumerated()), id: \.offset) { at, isDone in
					ZStack {
						if isDone == true {
							Circle().fill(paint.button).widgetAccentable()
							Image(systemName: WidgetWeek.done).font(.system(size: 8, weight: .black)).foregroundStyle(paint.onAccent)
						} else {
							// A day to come is thinner than one that went without.
							Circle().strokeBorder(paint.track, lineWidth: isDone == nil ? 1 : 3)
						}
					}
					.frame(width: WidgetWeek.side, height: WidgetWeek.side)
					.overlay { if at == today { Circle().inset(by: -2).stroke(paint.warm, lineWidth: 1.5) } }
					.frame(maxWidth: .infinity)
				}
			}
			.padding(.vertical, 2)
			Labels(labels: labels, now: today)
		}
		.frame(maxHeight: .infinity, alignment: .bottom)
	}

	private static let done = "checkmark"
}

/// A square for each day, a column for each week.
struct WidgetSquares: View {
	let levels: [Int?]
	let months: [WidgetPage.Month]
	let less, more: String
	@Environment(\.widgetPaint) private var paint
	private static let week = 7
	private static let gap: CGFloat = 2

	var body: some View {
		VStack(alignment: .leading, spacing: 2) {
			GeometryReader { room in
				let weeks = (levels.count + WidgetSquares.week - 1) / WidgetSquares.week
				let step = min(room.size.width / CGFloat(max(1, weeks)), (room.size.height - 14) / CGFloat(WidgetSquares.week))
				let side = max(1, step - WidgetSquares.gap)
				ZStack(alignment: .topLeading) {
					ForEach(months, id: \.week) { month in
						Text(verbatim: month.name).font(.system(size: 9)).foregroundStyle(paint.color(.dim)).fixedSize()
							.offset(x: CGFloat(month.week) * step, y: 0)
					}
					// One drawing for all of them: a view each would be hundreds.
					Canvas { context, _ in
						for (at, level) in levels.enumerated() {
							guard let level else { continue }
							let place = CGRect(
								x: CGFloat(at / WidgetSquares.week) * step, y: CGFloat(at % WidgetSquares.week) * step, width: side, height: side)
							context.fill(Path(roundedRect: place, cornerRadius: side * 0.25), with: .color(paint.level(level)))
						}
					}
					.offset(y: 13)
				}
			}
			if !less.isEmpty {
				HStack(spacing: 3) {
					Spacer()
					Text(verbatim: less)
					ForEach(0..<5, id: \.self) { RoundedRectangle(cornerRadius: 2).fill(paint.level($0)).frame(width: 7, height: 7) }
					Text(verbatim: more)
				}
				.font(.system(size: 9)).foregroundStyle(paint.color(.dim))
			}
		}
		.frame(maxHeight: .infinity)
	}
}

/// The keys of a layout.
struct WidgetKeys: View {
	let keys: WidgetPage.Keys
	@Environment(\.widgetPaint) private var paint
	private static let gap: CGFloat = 2.5
	/// How much wider than high a key may be, where the widget is flat.
	private static let widest: CGFloat = 1.15

	/// Where the keys stand in the room there is.
	private struct Places {
		let step, height, left, top: CGFloat
		let starts: [CGFloat]

		init(_ keys: WidgetPage.Keys, in room: CGSize) {
			let rows = CGFloat(max(1, keys.rows.count))
			let width = CGFloat(keys.width)
			let line: CGFloat = room.height / rows
			step = min(room.width / width, line * WidgetKeys.widest)
			height = min(step, line)
			left = (room.width - step * width) / 2
			top = (room.height - height * rows) / 2
			starts = keys.starts.map { CGFloat($0) }
		}

		var size: CGSize { CGSize(width: max(0, step - WidgetKeys.gap), height: max(0, height - WidgetKeys.gap)) }

		func offset(_ line: Int, _ at: Int) -> CGSize {
			CGSize(width: left + (starts[line] + CGFloat(at)) * step, height: top + CGFloat(line) * height)
		}
	}

	var body: some View {
		GeometryReader { room in
			let places = Places(keys, in: room.size)
			ZStack(alignment: .topLeading) {
				ForEach(Array(keys.rows.enumerated()), id: \.offset) { line, row in
					ForEach(Array(row.enumerated()), id: \.offset) { at, cap in key(cap, places.size).offset(places.offset(line, at)) }
				}
			}
			.frame(width: room.size.width, height: room.size.height, alignment: .topLeading)
		}
		.frame(maxHeight: .infinity)
	}

	private func key(_ cap: WidgetPage.Cap, _ size: CGSize) -> some View {
		let color = paint.cap(cap.heat)
		let shape = RoundedRectangle(cornerRadius: size.width * 0.2, style: .continuous)
		let letter = max(1, min(size.width, size.height) * 0.52)
		return Text(verbatim: cap.text).font(.system(size: letter, weight: cap.heat == nil ? .bold : .medium))
			.foregroundStyle(color.ink).lineLimit(1).minimumScaleFactor(0.5)
			.frame(width: size.width, height: size.height)
			.background(color.fill, in: shape)
			// Its color alone would not tell it from the others.
			.overlay { if cap.heat == nil { shape.strokeBorder(paint.color(.ink), lineWidth: 1) } }
	}
}

/// The eight fingers from left to right, as high as they are used, and the share of each hand.
struct WidgetHands: View {
	let fingers: [Double?]
	let values: [String]
	let sides: [WidgetPage.Part]
	@Environment(\.widgetPaint) private var paint

	var body: some View {
		VStack(spacing: 4) {
			HStack(alignment: .bottom, spacing: 12) {
				ForEach(Array(sides.enumerated()), id: \.offset) { side, _ in
					let half = fingers.count / 2
					HStack(alignment: .bottom, spacing: 4) {
						ForEach(side * half..<(side + 1) * half, id: \.self) { finger(at: $0, side) }
					}
				}
			}
			HStack(spacing: 12) {
				ForEach(Array(sides.enumerated()), id: \.offset) { at, part in
					HStack(spacing: 4) {
						Circle().fill(paint.series(at)).frame(width: 8, height: 8)
						Text(verbatim: part.name).foregroundStyle(paint.color(.dim))
						Text(verbatim: part.value).foregroundStyle(paint.color(.ink)).fontWeight(.semibold)
					}
					.font(.caption).lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity)
				}
			}
		}
		.frame(maxHeight: .infinity)
	}

	private func finger(at: Int, _ side: Int) -> some View {
		VStack(spacing: 1) {
			Text(verbatim: values[at]).font(.caption2).foregroundStyle(paint.color(.dim)).lineLimit(1).minimumScaleFactor(0.5)
			GeometryReader { room in
				RoundedRectangle(cornerRadius: 5, style: .continuous).fill(paint.series(side))
					.frame(height: max(3, room.size.height * (fingers[at] ?? 0))).frame(maxHeight: .infinity, alignment: .bottom)
			}
		}
		.frame(maxWidth: .infinity)
	}
}
