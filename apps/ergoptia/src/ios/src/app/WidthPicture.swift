// apps/ergoptia/src/ios/src/app/WidthPicture.swift

import KeyboardCore
import SwiftUI

/// The width of this screen beside the one from which a screen is wide: the mark moves with the slider under it.
struct WidthPicture: View {
	@EnvironmentObject private var model: AppModel
	private static let (height, line, round, dash) = (56.0, 2.0, 6.0, 4.0)
	/// How much of the width the widest limit takes, so that its mark stays inside, and that limit in points.
	private static let (room, most) = (0.96, 900.0)

	var body: some View {
		let (width, limit) = (model.screen.width, Double(model.settings.number(Situations.from)))
		let said = width >= limit ? Texts.Situations.thisWide : Texts.Situations.thisNarrow
		VStack(alignment: .leading) {
			Canvas { context, size in
				let unit = size.width * Self.room / max(Self.most, width)
				let screen = CGRect(x: Self.line, y: 3 * Self.line, width: width * unit - Self.line, height: size.height - 6 * Self.line)
				context.stroke(Path(roundedRect: screen, cornerRadius: Self.round), with: .color(.primary), lineWidth: Self.line)
				var mark = Path()
				mark.move(to: CGPoint(x: limit * unit, y: 0))
				mark.addLine(to: CGPoint(x: limit * unit, y: size.height))
				// A dash, not a color alone, tells the limit from the screen.
				context.stroke(mark, with: .color(.accentColor), style: StrokeStyle(lineWidth: Self.line, dash: [Self.dash, Self.dash]))
			}
			.frame(height: Self.height)
			.accessibilityHidden(true)
			Text(said.with("width", Int(width.rounded()))).fixedSize(horizontal: false, vertical: true)
		}
		.accessibilityElement(children: .combine)
	}
}
