// apps/ergoptia/src/ios/tests/unit/SystemBackupTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// What a new device finds of this one. The run on the simulators then checks that iOS was told so (run-simulator.mjs).
final class SystemBackupTests: XCTestCase {
	private func catalog() throws -> SettingsCatalog { try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)) }

	func testTheBackupsTakeAllButThePrivateCopiesUntilTheUserSaysNo() throws {
		func taken(_ settings: Settings) -> [SystemBackup.Folder] {
			SystemBackup.Folder.allCases.filter { $0.isTaken(settings.flag(SystemBackup.row)) }
		}
		var settings = try Settings(catalog())
		XCTAssertEqual(taken(settings), [.own, .group])
		settings[SystemBackup.row] = .flag(false)
		XCTAssertEqual(taken(settings), [])
	}

	/// What the privacy page says of the private copies and of the phrases noticed.
	func testWhatOnlyThisDeviceReadsIsInNoBackup() {
		XCTAssertEqual(Set(SystemBackup.Sealed.allCases), [.copies, .phrases])
		for file in SystemBackup.Sealed.allCases {
			for isWanted in [true, false] { XCTAssertFalse(file.folder.isTaken(isWanted), file.rawValue) }
		}
	}

	/// No settings come back when none were saved: what each program noted says why, and nothing starts to be saved again.
	func testANewDeviceRemembersThatNothingMustBeSaved() throws {
		let catalog = try catalog()
		XCTAssertFalse(try SystemBackup.first(catalog, noted: false).flag(SystemBackup.row))
		for noted in [nil, true] { XCTAssertEqual(try SystemBackup.first(catalog, noted: noted).encoded(), try Settings(catalog).encoded()) }
	}
}
