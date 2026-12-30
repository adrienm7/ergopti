// apps/ergoptia/src/ios/src/shared/ViewScreen.swift

import KeyboardCore
import UIKit

extension UIView {
	/// The screen this view is on. A foldable has two, and its main one may not be the one in use; only a view that no window
	/// holds yet has none of its own.
	var screen: Screen {
		let size = (window?.windowScene?.screen ?? .main).bounds.size
		return Screen(width: size.width, height: size.height)
	}
}
