// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeJournalLedgerTests.swift

// ==============================================================================
// MODULE: Owned Runtime Journal Ledger Tests
// DESCRIPTION:
// The text of a runtime install ledger: what a recovery accepts, and every
// line, field and order that makes it refuse rather than remove something.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeJournalLedgerTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private let header = #"{"kind":"header-v2","leaf":"fixture-only"}"#
	private let stage = ".runtime-install-00000000-0000-4000-8000-000000000000"
	private var fixture: OwnedRuntimeJournalFixture!

	override func setUpWithError() throws { fixture = try OwnedRuntimeJournalFixture() }
	override func tearDown() { fixture = nil }

	private func created(_ path: String, directory: Bool = true, device: String = "1", inode: String = "2",
						 owner: String = "3") -> String {
		#"{"kind":"created","path":"\#(path)","device":\#(device),"inode":\#(inode),"owner":\#(owner),"directory":\#(directory)}"#
	}

	private func recover(_ lines: [String]) throws {
		try fixture.writeLedger(lines.map { $0 + "\n" }.joined())
		_ = try fixture.recover()
	}

	private func assertAccepted(_ lines: [String], _ name: String = "", line: UInt = #line) {
		XCTAssertNoThrow(try recover(lines), name, line: line)
	}

	private func assertRefused(_ lines: [String], _ name: String = "", line: UInt = #line) {
		assertJournalRefuses(.cleanupPending, name.isEmpty ? lines.last ?? "" : name, line: line) { try recover(lines) }
	}

	func testALedgerIsWholeLinesUnderItsLimit() throws {
		for text in ["", "\n", header, header + "\n\n", "\n" + header + "\n"] {
			try fixture.writeLedger(text)
			assertJournalRefuses(.cleanupPending, text.debugDescription) { _ = try fixture.recover() }
		}
		let padding = { (size: Int) in String(repeating: " ", count: size - self.header.utf8.count - 1) + self.header }
		assertAccepted([padding(1_048_576)], "one mebibyte")
		assertRefused([padding(1_048_577)], "one byte more")
	}

	func testTheHeaderComesFirstOnceAndNamesThisHelper() throws {
		assertAccepted([header])
		assertRefused([header, header])
		assertJournalRefuses(.principal, "no header") { try recover([created(stage)]) }
		assertJournalRefuses(.principal, "another helper") {
			try recover([header.replacingOccurrences(of: "fixture-only", with: "other")])
		}
		try fixture.writeLedger(header + "\n")
		assertJournalRefuses(.principal, "the ledger of another helper") {
			_ = try OwnedRuntimeInstallJournal.fixtureRecover(parent: fixture.parent, foreignLeaf: true)
		}
	}

	func testEachKindHasExactlyItsFields() {
		let root = created(stage)
		for line in [
			#"{"kind":"header-v1","leaf":"fixture-only"}"#, #"{"kind":"header-v2"}"#,
			#"{"kind":"header-v2","leaf":"fixture-only","path":"a"}"#,
		] { assertRefused([line]) }
		for line in [
			#"{"kind":"later"}"#, #"{"kind":"publication-intent","path":"\#(stage)"}"#, #"{"kind":"retire-intent"}"#,
			#"{"kind":"retire-intent","path":"\#(stage)","leaf":"x"}"#, #"{"kind":"retired"}"#,
			root.replacingOccurrences(of: #","owner":3"#, with: ""),
			root.replacingOccurrences(of: "}", with: #","leaf":"x"}"#),
		] { assertRefused([header, root, line]) }
	}

	/// The same key spelled twice, one of them escaped, reads as one to a JSON decoder.
	func testARepeatedKeyIsRefusedHoweverItIsSpelled() {
		assertRefused([#"{"kind":"header-v2","leaf":"fixture-only","leaf":"fixture-only"}"#])
		assertRefused([#"{"kind":"header-v2","leaf":"other","\u006ceaf":"fixture-only"}"#])
		assertAccepted([#"{"\u006bind":"header-v2","leaf":"fixture-only"}"#])
	}

	func testSpacesAreFreeBetweenTokensAndNothingElseIs() {
		let tokens = ["{", #""kind""#, ":", #""header-v2""#, ",", #""leaf""#, ":", #""fixture-only""#, "}"]
		for place in 0...tokens.count {
			let line = { (gap: String) in (tokens[..<place] + [gap] + tokens[place...]).joined() }
			for gap in [" ", "\t", "\r", " \t\r "] { assertAccepted([line(gap)], "\(gap.debugDescription) at \(place)") }
			for gap in ["!", "\u{0B}", "\u{0E}", "{", "\""] {
				assertRefused([line(gap)], "\(gap.debugDescription) at \(place)")
			}
		}
	}

	func testALineCutAnywhereIsRefused() {
		for length in 1..<header.count { assertRefused([String(header.prefix(length))]) }
		let root = created(stage)
		for length in 1..<root.count { assertRefused([header, String(root.prefix(length))]) }
	}

	func testAValueIsATextABooleanOrAPlainNumber() {
		assertAccepted([header, created(stage, device: "0", owner: "0")])
		for value in ["01", "-1", "1.0", "1e3", "null", "[1]", "tru", "", "18446744073709551616x", "/", ":"] {
			assertRefused([header, created(stage, device: value)], value)
		}
		let name = created(stage + #"/a\"b]"#), slash = created(stage + #"/a\\"#)
		assertAccepted([header, created(stage), name, slash], "escaped characters in a name")
	}

	func testAStageIsNamedByAUniqueIdentifier() {
		for path in ["Runtime", ".runtime-install-", ".runtime-install-x", "x" + stage, stage + "/a", stage + "0"] {
			assertRefused([header, created(path)])
		}
		assertRefused([header, created(stage, directory: false)], "a stage is a folder")
		assertRefused([header, created(stage, inode: "0")], "no file has this number")
	}

	func testANameStaysInsideItsRecordedFolder() {
		let root = created(stage), file = created(stage + "/file", directory: false)
		let longest = stage + "/" + String(repeating: "a", count: 1024 - stage.utf8.count - 1)
		assertAccepted([header, root, created(longest)])
		assertAccepted([header, root, created(stage + "/a"), created(stage + "/a/b")])
		for path in [longest + "a", stage, stage + "/", stage + "//a", stage + "/.", stage + "/..", stage + "/a\\u0000b",
					 stage + "/absent/a", stage + "x/a", "other/a", stage + "/file/a"] {
			assertRefused([header, root, file, created(path)])
		}
		assertRefused([header, root, file, file], "the same name twice")
	}

	func testStepsComeInTheOrderOfAnInstall() {
		let root = created(stage), file = created(stage + "/a", directory: false)
		let publish = #"{"kind":"publication-intent"}"#
		let step = { (kind: String, path: String) in #"{"kind":"\#(kind)","path":"\#(path)"}"# }
		let begun = step("retire-intent", stage + "/a"), done = step("retired", stage + "/a")
		let accepted = [
			[root, file, publish], [root, file, begun], [root, file, begun, done],
			[root, file, begun, done, step("retire-intent", stage), step("retired", stage)],
		]
		for lines in accepted { assertAccepted([header] + lines, lines.last!) }
		let refused = [
			[publish], [begun], [done], [root, publish, publish], [root, publish, file], [root, file, publish, begun],
			[root, file, done], [root, file, begun, begun], [root, file, begun, publish], [root, begun],
			[root, file, step("retire-intent", stage)], [root, file, begun, step("retired", stage)],
			[root, file, begun, done, begun], [root, file, begun, done, done], [root, file, begun, done, publish],
			[root, file, begun, created(stage + "/b")], [root, file, begun, done, created(stage + "/b")],
		]
		for lines in refused { assertRefused([header] + lines, lines.joined(separator: " ")) }
	}

	func testAnInstallRecordsAtMostFourThousandAndNinetySixEntries() {
		let entries = [created(stage)] + (1..<4096).map { created(stage + "/\($0)", directory: false) }
		assertAccepted([header] + entries, "the last one")
		assertRefused([header] + entries + [created(stage + "/more")], "one more")
	}
#endif
}
