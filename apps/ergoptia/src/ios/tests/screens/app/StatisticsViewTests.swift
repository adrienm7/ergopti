// apps/ergoptia/src/ios/tests/screens/app/StatisticsViewTests.swift

import KeyboardCore
import SwiftUI
import XCTest

@testable import KeyboardSettings

/// The page of what was typed as the user has it.
@MainActor
final class StatisticsViewTests: AppPageTests {
	private static let needsAccess = "iOS ne laisse le clavier donner ces chiffres à l’application qu’avec l’accès complet."

	/// What the keyboard gave: today alone.
	private func counted() throws -> Statistics {
		let day = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: Date())
		let name = String(format: "%04d-%02d-%02d", day.year!, day.month!, day.day!)
		let json = #"{"days": {"\#(name)": {"keys": 4321, "errors": 12, "time": 600000, "produced": 0, "replaced": 0}}}"#
		return try JSONDecoder().decode(Statistics.self, from: Data(json.utf8))
	}

	func testShowsWhatWasTypedToday() throws {
		let counted = try counted()
		let model = try begin { try Store.files.save(counted, isShared: true) }
		present(model) { StatisticsRow(title: "Statistiques") }
		try enter("statistics")
		XCTAssertTrue(screen.has("Aujourd’hui"))
		let lines = model.statisticsRules.lines(counted.sum(days: 1, until: Date()))
		XCTAssertEqual(lines.count, 4)
		for line in lines.prefix(2) {
			XCTAssertTrue(screen.all.contains { ($0.name + $0.value).contains(line.name) && ($0.name + $0.value).contains(line.value) }, line.name)
		}
	}

	func testErasesThem() throws {
		let counted = try counted()
		let model = try begin { try Store.files.save(counted, isShared: true) }
		XCTAssertEqual(model.typed, counted)
		model.forgetStatistics()
		XCTAssertEqual(model.typed, Statistics(), "those the keyboard gave before are not shown again")
		XCTAssertNil(Store.files.sharedStatistics())
		XCTAssertNil(model.problem)
		model.readStatistics()
		XCTAssertNil(model.typed)
	}

	func testSaysWhyThereIsNone() throws {
		present(try begin()) { StatisticsRow(title: "Statistiques") }
		try enter("statistics")
		XCTAssertTrue(screen.has(Self.needsAccess))
		XCTAssertFalse(screen.has("Aujourd’hui"))
	}
}
