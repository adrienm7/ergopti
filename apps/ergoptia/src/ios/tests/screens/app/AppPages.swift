// apps/ergoptia/src/ios/tests/screens/app/AppPages.swift

import KeyboardCore
import SwiftUI
import XCTest

@testable import KeyboardSettings

/// Tests of the pages of the app: each begins with the settings of a new phone.
@MainActor
class AppPageTests: ScreenTests {
	/// The folder the app shares with the keyboard.
	private static var folder: URL { Store.files.pictureFile.deletingLastPathComponent() }

	/// Empties what the app keeps, writes what the test asks, and starts the settings again.
	func begin(_ prepare: () throws -> Void = {}) throws -> AppModel {
		for name in ["settings", "settings-before", "known", "wishes", "statistics"] {
			let file = Self.folder.appendingPathComponent("\(name).json")
			if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
		}
		// It outlives the settings, as on a phone that takes the place of another one.
		UserDefaults.standard.removeObject(forKey: SystemBackup.row)
		try prepare()
		return AppModel()
	}

	/// Shows some rows as a page of the app has them.
	func present(_ model: AppModel, @ViewBuilder rows: () -> some View) {
		let rows = rows()
		present(model, page: List { rows })
	}

	func present(_ model: AppModel, page: some View) {
		UIView.setAnimationsEnabled(false)
		show(UIHostingController(rootView: NavigationStack { page }.environmentObject(model)))
		screen.settle(Self.push)
	}

	/// How long iOS takes to bring a page without its animation, in seconds.
	private static let push = 0.3

	/// Goes to the page of a row, or leaves a page by its button.
	func enter(_ id: String, file: StaticString = #filePath, line: UInt = #line) throws {
		if !screen.has(id) { try screen.bring(id, file: file, line: line) }
		try screen.tap(id, file: file, line: line)
		screen.settle(Self.push)
	}

	/// Writes in a field as our keys do.
	func write(_ text: String, in id: String, file: StaticString = #filePath, line: UInt = #line) throws {
		let field = try XCTUnwrap(
			screen.views(UITextField.self).first { $0.accessibilityIdentifier == id || $0.placeholder == id },
			"no field « \(id) » among \(screen.names)", file: file, line: line)
		field.text = text
		field.sendActions(for: .editingChanged)
		screen.settle()
	}
}
