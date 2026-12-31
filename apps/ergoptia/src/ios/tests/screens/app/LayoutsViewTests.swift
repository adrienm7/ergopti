// apps/ergoptia/src/ios/tests/screens/app/LayoutsViewTests.swift

import KeyboardCore
import SwiftUI
import XCTest

@testable import KeyboardSettings

/// The list of the layouts as the user has it.
@MainActor
final class LayoutsViewTests: AppPageTests {
	private static let (filter, order) = ("layoutFilter", "layoutOrder")

	private func open() throws -> AppModel {
		let model = try begin()
		present(model, page: LayoutsView())
		return model
	}

	private func usual() { for id in [Self.filter, Self.order] { UserDefaults.standard.removeObject(forKey: id) } }

	func testATouchChoosesALayout() throws {
		usual()
		let model = try open()
		let used = "layout-\(model.settings.layout)"
		try screen.bring(used)
		XCTAssertTrue(try screen.find(used).name.contains("Utilisée"))
		let other = try XCTUnwrap(screen.all.map(\.id).first { id in id != used && model.layouts.contains { "layout-\($0.id)" == id } })
		try screen.tap(other)
		XCTAssertEqual("layout-\(model.settings.layout)", other)
		try screen.bring(other)
		XCTAssertTrue(try screen.find(other).name.contains("Utilisée"))
	}

	/// A list that hides some layouts says so, and one touch shows them all again.
	func testSaysWhichOrderIsInForce() throws {
		usual()
		defer { usual() }
		UserDefaults.standard.set(1, forKey: Self.order)
		_ = try open()
		XCTAssertTrue(screen.has("Tri : \(LayoutList.Order.all[1].title.localizedLowercase)"), "\(screen.names)")
		try screen.tap("layouts-reset")
		XCTAssertFalse(screen.has("layouts-reset"))
		XCTAssertEqual(UserDefaults.standard.integer(forKey: Self.order), 0)
	}
}
