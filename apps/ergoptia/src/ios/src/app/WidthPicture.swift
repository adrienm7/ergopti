// apps/ergoptia/src/ios/src/app/WidthPicture.swift

import KeyboardCore
import SwiftUI

/// The width of this screen beside the one from which a screen is wide: the mark moves with the slider under it.
struct WidthPicture: View {
	@EnvironmentObject private var model: AppModel
	private var look: Situations.Drawing { model.catalog.situations.drawing }

	var body: some View {
		let (width, limit) = (model.screen.width, Double(model.settings.number(Situations.from)))
		let said = width >= limit ? Texts.Situations.thisWide : Texts.Situations.thisNarrow
		VStack(alignment: .leading) {
			Canvas { context, size in
				let unit = size.width * look.room / max(look.most, width)
				let screen = CGRect(x: look.line, y: 3 * look.line, width: width * unit - look.line, height: size.height - 6 * look.line)
				context.stroke(Path(roundedRect: screen, cornerRadius: look.round), with: .color(.primary), lineWidth: look.line)
				var mark = Path()
				mark.move(to: CGPoint(x: limit * unit, y: 0))
				mark.addLine(to: CGPoint(x: limit * unit, y: size.height))
				// A dash, not a color alone, tells the limit from the screen.
				context.stroke(mark, with: .color(.accentColor), style: StrokeStyle(lineWidth: look.line, dash: [look.dash, look.dash]))
			}
			.frame(height: look.high)
			.accessibilityHidden(true)
			Text(said.with("width", Int(width.rounded()))).fixedSize(horizontal: false, vertical: true)
		}
		.accessibilityElement(children: .combine)
	}
}
