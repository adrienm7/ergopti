// apps/ergoptia/src/ios/src/shared/Backdrop.swift

import KeyboardCore
import UIKit

/// The picture behind the keys as it is drawn, for the parts over it to hide only what their signs need.
@MainActor
struct Backdrop {
	let behind: Behind
	/// The points of the picture for each point of the view that shows it.
	let scale: CGFloat
	weak var view: UIView?

	/// How opaque this part of a view must be, from 0 to 1.
	func opacity(of part: CGRect, in owner: UIView, fill: Tone, _ signs: [Tone]) -> CGFloat {
		guard let view else { return 1 }
		let place = owner.convert(part, to: view)
		let percents = signs.map { sign in
			behind.opacity(
				left: place.minX * scale, top: place.minY * scale, right: place.maxX * scale, bottom: place.maxY * scale, fill: fill,
				sign: sign,
				// A sign in color is made for the contrast of signs: it would never reach that of a text.
				contrast: sign.contrast(with: fill) >= Palette.textContrast ? Palette.textContrast : Palette.signContrast)
		}
		return CGFloat(percents.max() ?? 100) / 100
	}
}
