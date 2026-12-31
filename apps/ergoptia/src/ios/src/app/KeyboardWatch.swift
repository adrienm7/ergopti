// apps/ergoptia/src/ios/src/app/KeyboardWatch.swift

import UIKit

/// Says in the log when a field asks for a keyboard and how high the one that comes is, ours or that of iOS. With what our
/// keyboard says of itself, it tells why ours did not come (ios-openings.cjs). Only the test builds write it.
@MainActor
enum KeyboardWatch {
	static func begin() {
		#if DEBUG || MEASURED
			let center = NotificationCenter.default
			let height = UIResponder.keyboardFrameEndUserInfoKey
			for name in [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification] {
				_ = center.addObserver(forName: name, object: nil, queue: nil) { _ in Store.log.notice("a field waits for a keyboard") }
			}
			_ = center.addObserver(forName: UIResponder.keyboardDidShowNotification, object: nil, queue: nil) { said in
				let frame = said.userInfo?[height] as? CGRect ?? .zero
				Store.log.notice("a keyboard came, \(Int(frame.height)) high")
			}
			_ = center.addObserver(forName: UIResponder.keyboardDidHideNotification, object: nil, queue: nil) { _ in
				Store.log.notice("the keyboard left")
			}
		#endif
	}
}
