// apps/ergoptia/src/ios/tests/unit/PublishedFilesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// Every file of the languages, from the site to what the keyboard opens. For a prerelease, « ios.cjs read » runs it alone on
/// the files its applications will download, before they are published: the signed list of that prerelease, under the key of
/// the updates. The other days it reads those the build made for the tests.
final class PublishedFilesTests: XCTestCase {
	/// A site that holds the files of a folder, by the end of their address.
	private struct Site: FileSite {
		let folder: URL
		let list: String

		func read(_ address: String, most: Int, progress: @escaping @Sendable (Int) -> Void) async throws -> Data {
			let name = String(address.split(separator: "/").last ?? "")
			guard address.hasPrefix("https://"), name != "language-files.txt" || address == list,
				let data = try? Data(contentsOf: folder.appendingPathComponent(name)), data.count <= most
			else { throw FileTrouble.missing }
			return data
		}

		func network() async -> (isSaving: Bool, isMetered: Bool) { (false, false) }
	}

	func testEveryFileComesAndServes() async throws {
		let given = ProcessInfo.processInfo.environment["PHONE_FILES_FOLDER"].map { URL(fileURLWithPath: $0) }
		let made = Fixtures.out.appendingPathComponent(given == nil ? "carried" : "read")
		let policy = try FilePolicy(json: Data(contentsOf: made.appendingPathComponent("language_files.json")))
		let charset = try String(contentsOf: made.appendingPathComponent("words/charset.txt"), encoding: .utf8)
		let files = given ?? Fixtures.out.appendingPathComponent("trial/language-files")
		let checks = TestChecks()
		let text = try Data(contentsOf: files.appendingPathComponent(policy.catalog.file))
		let opened = FileCatalog.open(text, policy: policy, checks: checks, known: 0)
		XCTAssertEqual(opened.verdict, .newer, "the list is signed for this application")
		let entries = try XCTUnwrap(opened.catalog).files
		XCTAssertEqual(Set(entries.map(\.name.kind)), Set(policy.kinds.map(\.id)))
		func languages(_ kind: String) -> [String] { entries.filter { $0.name.kind == kind }.map(\.name.language) }

		let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		defer { try? FileManager.default.removeItem(at: folder) }
		let phone = LanguageFiles(
			folder: folder, carried: nil, policy: policy, checks: checks, site: Site(folder: files, list: policy.address), charset: charset,
			changed: { _ in })
		await phone.follow(.init(words: languages("words"), hotstrings: languages("hotstrings"), isAutomatic: true), .needed)
		let said = await phone.state
		XCTAssertNil(said.wrong)
		XCTAssertEqual(said.missing, [:])
		let served = LanguageFiles.served([folder], policy)
		XCTAssertEqual(served.keys.sorted(), entries.map(\.slot).sorted())
		for entry in entries {
			XCTAssertEqual(try XCTUnwrap(served[entry.slot], entry.slot).lastPathComponent, LanguageFile.folder(of: entry.file))
		}
	}
}
