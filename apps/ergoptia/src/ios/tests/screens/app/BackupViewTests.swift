// apps/ergoptia/src/ios/tests/screens/app/BackupViewTests.swift

import KeyboardCore
import SwiftUI
import XCTest

@testable import KeyboardSettings

/// What the backups of iOS take, as the user chooses it.
@MainActor
final class BackupViewTests: AppPageTests {
	func testTheBackupsOfIOSAreLeftAndRemembered() throws {
		let model = try begin()
		present(model, page: BackupView())
		let row = try XCTUnwrap(model.catalog.row(SystemBackup.row))
		try screen.bring(row.label)
		let toggle = try XCTUnwrap(screen.views(UISwitch.self).first)
		XCTAssertTrue(toggle.isOn, "a new phone finds what this one learned")
		toggle.setOn(false, animated: false)
		toggle.sendActions(for: .valueChanged)
		screen.settle()
		XCTAssertFalse(model.settings.flag(SystemBackup.row))
		XCTAssertEqual(UserDefaults.standard.object(forKey: SystemBackup.row) as? Bool, false, "it is noted outside of what is left out")
	}
}
