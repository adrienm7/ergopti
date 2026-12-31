// apps/ergoptia/src/ios/src/keyboard/FieldTarget.swift

import KeyboardCore
import UIKit

/// The field of the app, as the model writes in it.
/// iOS calls a keyboard on its main thread alone, which the shared code cannot know.
final class FieldTarget: TextTarget, @unchecked Sendable {
	private let proxy: @MainActor () -> UITextDocumentProxy
	/// The field of a page, which takes the keys while it is open.
	var search: SearchText?

	init(_ proxy: @escaping @MainActor () -> UITextDocumentProxy) { self.proxy = proxy }

	var before: String { search?.before ?? MainActor.assumeIsolated { proxy().documentContextBeforeInput ?? "" } }
	var after: String { search?.after ?? MainActor.assumeIsolated { proxy().documentContextAfterInput ?? "" } }
	var selected: String? { search == nil ? MainActor.assumeIsolated { proxy().selectedText } : nil }
	func insert(_ text: String) {
		if let search { return search.insert(text) }
		MainActor.assumeIsolated { proxy().insertText(text) }
	}
	func move(_ characters: Int) {
		if let search { return search.move(characters) }
		MainActor.assumeIsolated { proxy().adjustTextPosition(byCharacterOffset: characters) }
	}
	func deleteBackward() {
		if let search { return search.deleteBackward() }
		MainActor.assumeIsolated { proxy().deleteBackward() }
	}
}
