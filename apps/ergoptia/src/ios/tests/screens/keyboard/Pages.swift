// apps/ergoptia/src/ios/tests/screens/keyboard/Pages.swift

import KeyboardCore
import UIKit
import XCTest

/// What the pages over the keys are made from in the tests, with the data the keyboard carries.
@MainActor
enum Pages {
	static func settings(_ change: (inout Settings) -> Void = { _ in }) throws -> Settings {
		var settings = try Settings(Store.catalog())
		change(&settings)
		return settings
	}

	static func look(_ settings: Settings, isDark: Bool = true) -> Look {
		let screen = Screen(width: 390, height: 844)
		return Look(settings, sizes: Sizes(settings, screen.mode(isSplit: false), screen: screen), isDark: isDark)
	}
}

/// The keyboard as a page sees it: our keys write in the search the page opened last.
@MainActor
final class Keys: PageHost {
	private(set) var search: SearchText?
	private(set) var resized = 0

	func pageSearches(_ page: PageView, _ text: SearchText?) { search = text }

	func pageResized(_ page: PageView) { resized += 1 }

	/// Writes in the search, then lets the page show what it finds.
	func type(_ text: String, _ screen: Reader, file: StaticString = #filePath, line: UInt = #line) throws {
		try XCTUnwrap(search, "no search is open", file: file, line: line).insert(text)
		screen.settle()
	}
}
