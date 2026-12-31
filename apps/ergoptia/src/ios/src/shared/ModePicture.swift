// apps/ergoptia/src/ios/src/shared/ModePicture.swift

import KeyboardCore
import UIKit

/// The picture of a mode: a screen and the keyboard on it, as the data both phones share draws it. The keyboard and the
/// pages of settings tint it.
enum ModePicture {
	private static let line = CGFloat(ModeData.Drawn.pictureLine)
	private static let corner = CGFloat(ModeData.Drawn.pictureCorner)

	static func image(_ mode: KeyboardMode, isWide: Bool) -> UIImage {
		let sides = isWide ? ModeData.Drawn.pictureWide : ModeData.Drawn.pictureNarrow
		let size = CGSize(width: sides[0], height: sides[1])
		return UIGraphicsImageRenderer(size: size).image { _ in
			UIColor.black.set()
			let screen = CGRect(origin: .zero, size: size).insetBy(dx: line / 2, dy: line / 2)
			let edge = UIBezierPath(roundedRect: screen, cornerRadius: corner)
			edge.lineWidth = line
			edge.stroke()
			let inside = screen.insetBy(dx: 2 * line, dy: 2 * line)
			for part in mode.parts(isWide: isWide) {
				let keys = CGRect(
					x: inside.minX + CGFloat(part.left) * inside.width, y: inside.minY + CGFloat(part.top) * inside.height,
					width: CGFloat(part.width) * inside.width, height: CGFloat(part.height) * inside.height)
				UIBezierPath(roundedRect: keys, cornerRadius: line).fill()
			}
		}
		.withRenderingMode(.alwaysTemplate)
	}
}
