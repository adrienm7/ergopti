// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/EmbeddedEngineRenameTests.swift

import XCTest
@testable import ErgoptiPlus

/// TODO of 2026-12-21: renaming the embedded engine explains its permissions once, and only after a real rename.
final class EmbeddedEngineRenameTests: XCTestCase {
	func testOnlyARecordedOtherFolderAsksForTheNotice() {
		let current = Identifiers.App.engineBundle
		XCTAssertFalse(EmbeddedEngineRename.needsNotice(recorded: nil, current: current),
			"a fresh install or a build before the record proves no rename")
		XCTAssertFalse(EmbeddedEngineRename.needsNotice(recorded: current, current: current))
		XCTAssertTrue(EmbeddedEngineRename.needsNotice(recorded: "Former.app", current: current))
	}

	func testTheNoticeKeyIsTheSharedLogicalKeyInTheStorageNamespace() {
		XCTAssertEqual(EmbeddedEngineRename.noticeSettingKey,
			"ergopti." + Identifiers.MacosNotifications.engineRenameNoticeSetting)
		XCTAssertNotEqual(EmbeddedEngineRename.noticeSettingKey, FormerIdentityMigration.noticeSettingKey)
	}
}
