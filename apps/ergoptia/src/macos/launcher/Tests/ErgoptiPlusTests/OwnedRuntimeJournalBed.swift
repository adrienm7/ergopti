// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeJournalBed.swift

// ==============================================================================
// MODULE: Owned Runtime Journal Bed
// DESCRIPTION:
// The journal the administrator's helper really opens, over the files of a
// journal fixture. Each time it looks at its rights, a test may take them away
// or change a file.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeJournalBed {
	/// The looks at the rights since the last operation began, and what happens at each.
	private final class Looks {
		var count = 0, rights: (uid_t, uid_t) = (0, 0)
		var next: (Int) -> Void = { _ in }
	}
	let files: OwnedRuntimeJournalFixture
	var site: OwnedRuntimeHelperSite
	private let looks = Looks()
	var rights: (uid_t, uid_t) { get { looks.rights } set { looks.rights = newValue } }
	var runtime: URL { files.parent.appendingPathComponent("Runtime") }

	init(_ helper: OwnedRuntimeHelperFixture) throws {
		files = try OwnedRuntimeJournalFixture()
		site = helper.site.helper
		site.support = files.parent
		site.surroundings.users = { [looks] in
			looks.count += 1
			looks.next(looks.count)
			return looks.rights
		}
	}
	/// Runs one operation, whose looks count from one.
	func operate<T>(onLook: @escaping (Int) -> Void = { _ in }, _ body: () throws -> T) rethrows -> T {
		looks.count = 0
		looks.next = onLook
		defer { looks.next = { _ in } }
		return try body()
	}
	/// The rights are lost at this look and stay lost.
	func operate<T>(losingRightsAt look: Int, _ body: () throws -> T) rethrows -> T {
		defer { rights = (0, 0) }
		return try operate(onLook: { [looks] in if $0 == look { looks.rights = (501, 501) } }, body)
	}

	func create() throws -> OwnedRuntimeInstallJournal { try XCTUnwrap(OwnedRuntimeInstallJournal.create(site)) }
	/// A journal that recorded its stage and these files, whose folders come first.
	func begin(_ entries: [String] = ["App/", "App/main", "receipt"]) throws -> OwnedRuntimeInstallJournal {
		let journal = try create()
		try files.makeFolder()
		try files.recordRoot(in: journal)
		for entry in entries {
			let name = entry.hasSuffix("/") ? String(entry.dropLast()) : entry
			if name == entry { try files.makeFile(name) } else { try files.makeFolder(name) }
			try files.record(name, in: journal)
		}
		return journal
	}
	/// The same, announced and under the final name.
	func published(_ entries: [String] = ["App/", "App/main", "receipt"]) throws -> OwnedRuntimeInstallJournal {
		let journal = try begin(entries)
		try journal.beginPublication()
		XCTAssertEqual(Darwin.rename(files.stageURL.path, runtime.path), 0)
		return journal
	}
	/// Everything below the folder, and the text of the ledger.
	func state() -> [String] {
		let ledger = (try? String(contentsOf: files.ledger, encoding: .utf8)) ?? "no ledger"
		return ((try? FileManager.default.subpathsOfDirectory(atPath: files.parent.path)) ?? []).sorted() + [ledger]
	}
	var hasLedger: Bool { Darwin.access(files.ledger.path, F_OK) == 0 }
}
#endif
